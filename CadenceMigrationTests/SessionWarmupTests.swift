import CadenceCore
import Foundation
import SwiftData
import XCTest

@MainActor
final class SessionWarmupTests: XCTestCase {
    private func fixture(withCardio: Bool = true) throws -> (ModelContainer, Program, ProgramDay) {
        let schema = Schema(versionedSchema: CadenceSchemaV16.self)
        let store = try ModelContainer(for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let context = store.mainContext
        let program = Program(name: "Synthetic strength")
        let day = ProgramDay(name: "Synthetic day", order: 0)
        context.insert(program)
        context.insert(day)
        program.days.append(day)
        let squat = Exercise(name: "Back Squat", category: .main, type: .barbell, movementGroup: "squat")
        let lift = ProgramLift(exerciseName: squat.name, role: .main, baseWeightLb: 185, estimatedMaxLb: 225)
        squat.id = UUID().uuidString
        lift.exerciseID = squat.id
        context.insert(squat)
        context.insert(lift)
        day.lifts.append(lift)
        for name in ["Stair Climber", "Ruck", "Walk"] {
            let exercise = Exercise(name: name, category: .conditioning, type: .conditioning,
                                    movementGroup: "conditioning")
            exercise.id = UUID().uuidString
            context.insert(exercise)
            if withCardio && name == "Stair Climber" {
                let slot = ProgramAccessory(exerciseName: name, sets: 1, minReps: 1, maxReps: 1,
                                            currentReps: 1, targetSeconds: 480, durationStepSeconds: 0,
                                            weightLb: 0, incrementLb: 0)
                slot.exerciseID = exercise.id
                slot.capacityManaged = false
                slot.maximumSets = 1
                context.insert(slot)
                day.accessories.append(slot)
            }
        }
        try context.save()
        return (store, program, day)
    }

    func testWarmupLeadsTheSessionAndOnlyStrengthWorkAdvancesThisDay() throws {
        let (store, program, day) = try fixture()
        let context = store.mainContext
        let session = try ProgramSession.make(program: program, day: day, context: context)
        XCTAssertEqual(session.orderedExercises.compactMap { $0.exercise?.name }, ["Stair Climber", "Back Squat"])
        XCTAssertEqual(session.programPlanNames, ["Back Squat", "Stair Climber"])
        let first = try XCTUnwrap(session.orderedExercises.first)
        XCTAssertEqual(first.programSlotID, day.accessories.first?.id)
        XCTAssertEqual(first.sets.count, 1)
        let timed = try XCTUnwrap(first.orderedSets.first)
        XCTAssertTrue(timed.isWarmup)
        XCTAssertEqual(timed.prescriptionBlock, .conditioning)
        XCTAssertEqual(timed.durationSeconds, 480)
        XCTAssertEqual(timed.status, .planned)
        timed.status = .completed
        XCTAssertFalse(session.hasCompletedProgramInstruction)
        let lift = try XCTUnwrap(session.orderedExercises.last)
        XCTAssertTrue(lift.orderedSets.contains { $0.isWarmup }, "Keep the lift's own ramp")
        let work = try XCTUnwrap(lift.prescribedSets.first)
        work.status = .completed
        XCTAssertTrue(session.hasCompletedProgramInstruction)
    }

    // [INV-RUCK-CARRIES-ITS-LOAD] A pack is specific to the activity chosen today.
    func testSwitchPersistsOnlyOnThisSessionAndRejectsReplacingLoggedWork() throws {
        let (store, program, day) = try fixture()
        let context = store.mainContext
        let session = try ProgramSession.make(program: program, day: day, context: context)
        try context.save()
        let exercises = try context.fetch(FetchDescriptor<Exercise>())
        let ruck = try XCTUnwrap(exercises.first { $0.name == "Ruck" })
        let walk = try XCTUnwrap(exercises.first { $0.name == "Walk" })
        let before = try XCTUnwrap(session.orderedExercises.first)
        let setID = try XCTUnwrap(before.orderedSets.first?.syncID)
        before.orderedSets.first?.durationSeconds = 495
        XCTAssertTrue(SessionWarmup.choose(ruck, in: session, program: program, context: context))

        // Resolve from a fresh context to prove both save and resume.
        let fresh = ModelContext(store)
        let storedProgram = try XCTUnwrap(fresh.fetch(FetchDescriptor<Program>()).first)
        let storedDay = try XCTUnwrap(storedProgram.nextDay)
        let slot = try XCTUnwrap(storedDay.accessories.first)
        XCTAssertEqual(slot.exerciseName, "Stair Climber")
        XCTAssertEqual(slot.weightLb, 0)
        let resumed = try ProgramSession.make(program: storedProgram, day: storedDay, context: fresh)
        XCTAssertEqual(resumed.id, session.id)
        XCTAssertEqual(try fresh.fetchCount(FetchDescriptor<WorkoutSession>()), 1)
        XCTAssertEqual(resumed.orderedExercises.compactMap { $0.exercise?.name }, ["Ruck", "Back Squat"])
        let entry = try XCTUnwrap(resumed.orderedExercises.first)
        XCTAssertEqual(entry.exerciseID, ruck.id)
        XCTAssertEqual(entry.programSlotID, slot.id)
        XCTAssertEqual(entry.syncID, before.syncID)
        let set = try XCTUnwrap(entry.orderedSets.first)
        XCTAssertEqual(set.syncID, setID)
        XCTAssertEqual(set.weightLb, 20)
        XCTAssertEqual(set.durationSeconds, 495)
        XCTAssertEqual(set.plannedDurationSeconds, 480)
        let storedWalk = try XCTUnwrap(fresh.fetch(FetchDescriptor<Exercise>()).first { $0.id == walk.id })
        XCTAssertTrue(SessionWarmup.choose(storedWalk, in: resumed, program: storedProgram, context: fresh))
        XCTAssertEqual(set.weightLb, 0)
        set.status = .completed
        set.durationSeconds = 495
        try fresh.save()
        let stairs = try XCTUnwrap(fresh.fetch(FetchDescriptor<Exercise>()).first { $0.name == "Stair Climber" })
        XCTAssertFalse(SessionWarmup.choose(stairs, in: resumed, program: storedProgram, context: fresh))
        XCTAssertEqual(entry.exerciseID, walk.id)
        XCTAssertEqual(set.durationSeconds, 495)
        XCTAssertEqual(set.status, .completed)
    }

    func testOptionalWarmupUsesOneSessionOnlyEntry() throws {
        let (store, program, day) = try fixture(withCardio: false)
        program.equipmentPolicy = .freeWeightsOnly
        let context = store.mainContext
        let session = try ProgramSession.make(program: program, day: day, context: context)
        let exercises = try context.fetch(FetchDescriptor<Exercise>())
        for name in ["Walk", "Ruck"] {
            let choice = try XCTUnwrap(exercises.first { $0.name == name })
            XCTAssertTrue(SessionWarmup.choose(choice, in: session, program: program, context: context))
        }
        XCTAssertEqual(program.equipmentPolicy, .freeWeightsOnly)
        XCTAssertTrue(day.accessories.isEmpty)
        XCTAssertEqual(try ProgramSession.make(program: program, day: day, context: context).id, session.id)
        XCTAssertEqual(session.programPlanNames, ["Back Squat"])
        XCTAssertEqual(session.orderedExercises.compactMap { $0.exercise?.name }, ["Ruck", "Back Squat"])
        let first = try XCTUnwrap(session.orderedExercises.first)
        XCTAssertNil(first.programSlotID)
        XCTAssertEqual(first.orderedSets.first?.durationSeconds, 600)
        XCTAssertEqual(first.orderedSets.first?.isWarmup, true)
    }

    // [INV-TIMED-WARMUP-ACTIVITY] Completed miles survive without becoming strength work.
    func testHealthContentIncludesOnlyPerformedCardioAndWork() throws {
        let (store, program, day) = try fixture()
        let context = store.mainContext
        let session = try ProgramSession.make(program: program, day: day, context: context)
        let ruck = try XCTUnwrap(context.fetch(FetchDescriptor<Exercise>()).first { $0.name == "Ruck" })
        XCTAssertTrue(SessionWarmup.choose(ruck, in: session, program: program, context: context))
        let cardio = try XCTUnwrap(session.orderedExercises.first)
        let timed = try XCTUnwrap(cardio.orderedSets.first)
        timed.distanceMiles = 0.75
        let lift = try XCTUnwrap(session.orderedExercises.last)
        let ramp = try XCTUnwrap(lift.orderedSets.first { $0.isWarmup })
        ramp.status = .completed
        timed.status = .completed
        XCTAssertFalse(session.hasCompletedWork)
        XCTAssertFalse(session.hasCompletedProgramInstruction)
        XCTAssertTrue(lift.completedActivitySets.isEmpty)
        XCTAssertEqual(session.healthWorkoutContent.modality, .hiking)
        let work = try XCTUnwrap(lift.prescribedSets.first)
        work.status = .completed
        XCTAssertTrue(cardio.workingSets.isEmpty)
        XCTAssertEqual(cardio.workingVolumeLb, 0)
        XCTAssertEqual(session.healthWorkoutContent.modality, .crossTraining)
        XCTAssertEqual(session.healthWorkoutContent.milesByBasis, [.foot: 0.75])
        for status in [SetStatus.skipped, .planned] {
            timed.status = status
            XCTAssertEqual(session.healthWorkoutContent.modality, .traditionalStrength)
            XCTAssertTrue(session.healthWorkoutContent.milesByBasis.isEmpty)
        }
    }

    func testIntervalsRemainAfterLiftsAsScheduledWork() throws {
        let (store, program, day) = try fixture()
        let slot = try XCTUnwrap(day.accessories.first)
        slot.conditioningEffortRaw = "interval"
        let session = try ProgramSession.make(program: program, day: day, context: store.mainContext)
        XCTAssertEqual(session.orderedExercises.compactMap { $0.exercise?.name }, ["Back Squat", "Stair Climber"])
        let set = try XCTUnwrap(session.orderedExercises.last?.orderedSets.first)
        XCTAssertFalse(set.isWarmup)
        set.status = .completed
        XCTAssertTrue(session.hasCompletedProgramInstruction)
    }
}
