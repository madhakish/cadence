#if DEBUG
import Foundation
import SwiftData
import CadenceCore

/// Deterministic, disposable content for the iPhone visual-regression suite.
/// Production startup never calls this type; `AppBootstrap` gates it behind
/// the explicit `--visual-proof` launch argument and an in-memory container.
enum VisualProofSeed {
    private static let calendar = Calendar(identifier: .gregorian)

    static func install(in context: ModelContext) throws {
        let exercises = try context.fetch(FetchDescriptor<Exercise>())
        guard let squat = exercises.first(where: { $0.name == "Back Squat" }),
              let rdl = exercises.first(where: { $0.name == "Romanian Deadlift" })
        else {
            throw NSError(
                domain: "Cadence.VisualProof",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "The seeded proof exercises are missing."]
            )
        }
        guard let gym = try context.fetch(FetchDescriptor<Gym>()).first else {
            throw NSError(
                domain: "Cadence.VisualProof",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "The seeded proof gym is missing."]
            )
        }

        // A pound bar at a kilogram-only rack is the mixed-unit case that is
        // easiest to misunderstand between sets. Keep the real metadata and
        // solver in charge; the fixture supplies inventory, never a fake stack.
        gym.name = "Foundry Barbell"
        gym.defaultBar = .bar45lb
        gym.plateToggles = Plate.allStandard.map {
            PlateToggle(plate: $0, enabled: $0.unit == .kg)
        }
        gym.collarWeightLb = 0
        gym.loadingPolicy = .closest
        // #55: `--plate-theme=<id>` puts a shipped theme on the fixture gym so
        // the visual proof captures each look; without it the backfill's
        // inference applies (an all-kilogram rack reads as IWF Competition).
        if let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--plate-theme=") }),
           let theme = PlateThemeID(rawValue: String(argument.dropFirst("--plate-theme=".count))) {
            gym.plateTheme = theme
        }
        squat.stationDenomination = .kg
        rdl.stationDenomination = .kg
        squat.notes = "High-bar stance. Brace before the walkout; drive evenly through the whole foot."

        if let settings = try context.fetch(FetchDescriptor<AppSettings>()).first {
            settings.unitDisplay = .lbPrimary
            settings.themeNameRaw = ThemeName.carbon.rawValue
            if let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--app-theme=") }),
               let theme = ThemeName(rawValue: String(argument.dropFirst("--app-theme=".count))) {
                settings.themeNameRaw = theme.rawValue
            }
            settings.haptics = false
        }

        let program = Program(
            name: "Foundry Hypertrophy",
            focus: .hypertrophy,
            cycleNumber: 3,
            currentWeek: 2,
            nextDayIndex: 0,
            roundingLb: 5,
            isActive: true
        )
        program.coachEnabled = false
        context.insert(program)

        let day = ProgramDay(name: "Lower Forge", order: 0)
        day.trainingIntent = .volume
        context.insert(day)
        program.days.append(day)

        let squatSlot = ProgramLift(
            exerciseName: squat.name,
            role: .main,
            order: 0,
            prescription: .hypertrophy,
            baseWeightLb: 139,
            estimatedMaxLb: 185
        )
        squatSlot.exerciseID = squat.id
        context.insert(squatSlot)
        day.lifts.append(squatSlot)

        let rdlSlot = ProgramLift(
            exerciseName: rdl.name,
            role: .complementary,
            order: 1,
            prescription: .automatic,
            baseWeightLb: 183,
            estimatedMaxLb: 235
        )
        rdlSlot.exerciseID = rdl.id
        context.insert(rdlSlot)
        day.lifts.append(rdlSlot)

        try addHistoricalSquatSessions(
            exercise: squat,
            gym: gym,
            program: program,
            slot: squatSlot,
            context: context
        )
        try addOpenSession(
            squat: squat,
            rdl: rdl,
            gym: gym,
            program: program,
            squatSlot: squatSlot,
            rdlSlot: rdlSlot,
            context: context
        )
        try addWoodSplittingActivity(context: context)
        if ProcessInfo.processInfo.arguments.contains("--hold-timer-proof"),
           let plank = exercises.first(where: { $0.name == "Plank" }),
           let session = try context.fetch(FetchDescriptor<WorkoutSession>()).first(where: { !$0.isCompleted }) {
            for entry in session.exercises {
                for set in entry.sets { set.status = .completed }
            }
            let entry = SessionExercise(order: 2, exercise: plank)
            entry.exerciseID = plank.id
            context.insert(entry)
            session.exercises.append(entry)
            let seconds = ProcessInfo.processInfo.arguments.contains("--hold-short-proof") ? 3 : 30
            let set = SetEntry(order: 0, weightLb: 0, reps: 1, durationSeconds: seconds)
            set.plannedDurationSeconds = seconds
            appendSet(set, to: entry, context: context)
        }
        // Additional DP-1 calculator states alter only this disposable rack.
        // The production solver and calculator remain the owners of results.
        if ProcessInfo.processInfo.arguments.contains("--body-proof") {
            context.insert(BodyweightEntry(date: Date(), weightLb: 181.5, bodyFatPercent: 16.5))
        }
        applyPlateProofScenario(to: gym, context: context)
        try context.save()
        // The DEBUG-only visual fixture is synthetic and in memory. Replay
        // its real portable export on web for comparable cross-client proof;
        // no production store or athlete data is read by this path.
        let fixtureURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("cadence-visual-proof.json")
        if !ProcessInfo.processInfo.arguments.contains(where: {
            $0.hasPrefix("--plate-proof=") || $0.hasPrefix("--plate-theme=") || $0.hasPrefix("--app-theme=")
        }) {
            try ExportService.jsonData(context: context).write(to: fixtureURL, options: .atomic)
        }
        // The library can change after sets have captured their load meaning.
        // Make the last prescribed set the heaviest, with a different basis
        // from both its siblings and the current exercise definition. Keep
        // the lighter sets heavy enough to put plates on the fixture's bar.
        if ProcessInfo.processInfo.arguments.contains("--today-load-basis-proof"),
           let session = try context.fetch(FetchDescriptor<WorkoutSession>()).first(where: { !$0.isCompleted }) {
            let loads: [(Double, LoadBasis)] = [(60, .perImplement), (80, .assisted)]
            for (entry, load) in zip(session.orderedExercises, loads) {
                for set in entry.prescribedSets {
                    set.weightLb = 55
                    set.loadBasis = .totalBar
                }
                if let heaviest = entry.prescribedSets.last {
                    heaviest.weightLb = load.0
                    heaviest.loadBasis = load.1
                }
            }
            squat.loadBasis = .totalBar
            rdl.loadBasis = .externalTotal
            try context.save()
        }
        // Screenshot-only empty states, after exporting the canonical matrix
        // fixture. This container is disposable; no production data is opened.
        if ProcessInfo.processInfo.arguments.contains("--equipment-empty-proof") {
            for program in try context.fetch(FetchDescriptor<Program>()) { context.delete(program) }
            let unlogged = Exercise(name: "Synthetic unlogged accessory", category: .accessory, type: .dumbbell)
            unlogged.id = StableID.exerciseLegacyID(name: unlogged.name)
            context.insert(unlogged)
            try context.save()
        }
    }

    private static func applyPlateProofScenario(to gym: Gym, context: ModelContext) {
        let scenario = ProcessInfo.processInfo.arguments.first { $0.hasPrefix("--plate-proof=") }
            .map { String($0.dropFirst("--plate-proof=".count)) }
        if scenario == "lb-exact" {
            gym.plateToggles = Plate.allStandard.map { PlateToggle(plate: $0, enabled: $0.unit == .lb) }
        } else if scenario == "kg-change" {
            gym.defaultBar = .bar20kg
            if let settings = try? context.fetch(FetchDescriptor<AppSettings>()).first {
                settings.unitDisplay = .kgPrimary
            }
        } else if scenario == "astra-custom-faces" {
            gym.plateTheme = .lbBlackIron
            gym.plateToggles = [
                Plate(value: 1.125, unit: .kg), Plate(value: 1.125, unit: .lb), Plate(value: 1.13, unit: .lb),
                Plate(value: 20, unit: .kg), Plate(value: 45, unit: .lb)
            ].map { PlateToggle(plate: $0) }
        } else if scenario == "unreachable" {
            gym.plateToggles = Plate.allStandard.map { PlateToggle(plate: $0, enabled: $0.unit == .lb && $0.value == 45) }
            gym.loadingPolicy = .exact
        } else if scenario == "workout-rack-mismatch" {
            gym.plateToggles = [PlateToggle(plate: Plate(value: 20, unit: .kg))]
        }
    }

    private static func addOpenSession(
        squat: Exercise,
        rdl: Exercise,
        gym: Gym,
        program: Program,
        squatSlot: ProgramLift,
        rdlSlot: ProgramLift,
        context: ModelContext
    ) throws {
        let session = WorkoutSession(
            date: Date.now.addingTimeInterval(-24 * 60),
            notes: "",
            gymID: gym.id,
            gymName: gym.name
        )
        session.programID = program.id
        session.programName = program.name
        session.programTemplateID = "visual-proof"
        session.programCycleNumber = program.cycleNumber
        session.programWeek = program.currentWeek
        session.programDayIndex = 0
        session.programPlanNames = [squat.name, rdl.name]
        context.insert(session)

        let squatLoad = solution(targetLb: 139, gym: gym)
        let squatEntry = entry(
            order: 0,
            exercise: squat,
            slot: squatSlot,
            programRole: .main,
            targetLb: 139,
            plannedLb: squatLoad.loadout.totalLb,
            sets: 3,
            reps: 6,
            context: context
        )
        session.exercises.append(squatEntry)

        appendSet(
            SetEntry(order: 0, weightLb: gym.defaultBar.lb, reps: 8, isWarmup: true,
                     status: .completed, enteredUnit: .lb,
                     targetWeightLb: gym.defaultBar.lb, plannedWeightLb: gym.defaultBar.lb,
                     plannedReps: 8, prescriptionBlock: .warmup),
            to: squatEntry,
            context: context
        )
        let secondWarmup = solution(targetLb: 89, gym: gym).loadout.totalLb
        appendSet(
            SetEntry(order: 1, weightLb: secondWarmup, reps: 5, isWarmup: true,
                     status: .completed, enteredUnit: .lb,
                     targetWeightLb: 89, plannedWeightLb: secondWarmup,
                     plannedReps: 5, prescriptionBlock: .warmup),
            to: squatEntry,
            context: context
        )
        for index in 0..<3 {
            appendSet(
                SetEntry(
                    order: index + 2,
                    weightLb: squatLoad.loadout.totalLb,
                    reps: 6,
                    status: index == 0 ? .completed : .planned,
                    enteredUnit: .lb,
                    targetWeightLb: 139,
                    plannedWeightLb: squatLoad.loadout.totalLb,
                    plannedReps: 6,
                    prescriptionBlock: .work
                ),
                to: squatEntry,
                context: context
            )
        }

        let rdlLoad = solution(targetLb: 183, gym: gym)
        let rdlEntry = entry(
            order: 1,
            exercise: rdl,
            slot: rdlSlot,
            programRole: .complementary,
            targetLb: 183,
            plannedLb: rdlLoad.loadout.totalLb,
            sets: 3,
            reps: 8,
            context: context
        )
        session.exercises.append(rdlEntry)
        for index in 0..<3 {
            appendSet(
                SetEntry(
                    order: index,
                    weightLb: rdlLoad.loadout.totalLb,
                    reps: 8,
                    status: .planned,
                    enteredUnit: .lb,
                    targetWeightLb: 183,
                    plannedWeightLb: rdlLoad.loadout.totalLb,
                    plannedReps: 8,
                    prescriptionBlock: .work
                ),
                to: rdlEntry,
                context: context
            )
        }

        if ProcessInfo.processInfo.arguments.contains("--plate-proof=workout-custom-stack") {
            let bar = Bar.bar15kg
            let plates = [Plate(value: 20, unit: .kg), Plate(value: 1.125, unit: .kg), Plate(value: 1.125, unit: .lb)]
            gym.plateToggles = plates.map { PlateToggle(plate: $0) }
            gym.collarWeightLb = 2
            squat.stationDenomination = nil
            squatEntry.barID = bar.id
            let weightLb = bar.lb + gym.collarWeightLb + 2 * plates.reduce(0) { $0 + $1.lb }
            for set in squatEntry.prescribedSets where set.status == .planned {
                set.weightLb = weightLb
                set.plannedWeightLb = weightLb
                set.targetWeightLb = weightLb
            }
        }
    }

    private static func addHistoricalSquatSessions(
        exercise: Exercise,
        gym: Gym,
        program: Program,
        slot: ProgramLift,
        context: ModelContext
    ) throws {
        for (index, target) in [125.0, 132.0, 136.0].enumerated() {
            let date = calendar.date(byAdding: .day, value: -21 + index * 7, to: .now) ?? .now
            let session = WorkoutSession(date: date, gymID: gym.id, gymName: gym.name)
            session.isCompleted = true
            session.completedAt = date.addingTimeInterval(62 * 60)
            session.programID = program.id
            session.programName = program.name
            session.programCycleNumber = max(1, program.cycleNumber - 1)
            session.programWeek = index + 1
            session.programDayIndex = 0
            context.insert(session)

            let load = solution(targetLb: target, gym: gym).loadout.totalLb
            let historyEntry = entry(
                order: 0,
                exercise: exercise,
                slot: slot,
                programRole: .main,
                targetLb: target,
                plannedLb: load,
                sets: 3,
                reps: 6,
                context: context
            )
            session.exercises.append(historyEntry)
            appendSet(
                SetEntry(order: 0, weightLb: load, reps: 6, status: .completed,
                         enteredUnit: .lb, targetWeightLb: target,
                         plannedWeightLb: load, plannedReps: 6),
                to: historyEntry,
                context: context
            )
        }
    }

    private static func addWoodSplittingActivity(context: ModelContext) throws {
        let start = calendar.date(byAdding: .day, value: -1, to: .now) ?? .now
        _ = try ActivitySession.create(
            input: .init(
                kind: .woodSplitting,
                startDate: start,
                durationSeconds: 4 * 3_600 + 20 * 60,
                sessionRPE: 8.5,
                loadLb: Weight.toLb(8, from: .kg),
                notes: "Oak rounds after rain; Fiskars IsoCore maul.",
                woodSplitting: .init(
                    rounds: 38,
                    splitPieces: 214,
                    estimatedStrikes: 510,
                    cordVolume: 0.42
                ),
                enteredUnit: .kg
            ),
            context: context
        )
    }

    private static func solution(targetLb: Double, gym: Gym) -> PlateSolution {
        PlateMath.solve(
            targetLb: targetLb,
            bar: gym.defaultBar,
            plates: gym.availablePlates,
            collarLb: gym.collarWeightLb,
            policy: gym.loadingPolicy
        )
    }

    private static func entry(
        order: Int,
        exercise: Exercise,
        slot: ProgramLift,
        programRole: LiftRole,
        targetLb: Double,
        plannedLb: Double,
        sets: Int,
        reps: Int,
        context: ModelContext
    ) -> SessionExercise {
        let result = SessionExercise(order: order, exercise: exercise)
        result.exerciseID = exercise.id
        result.stampBarID(for: exercise, bar: .bar45lb)
        result.programRole = programRole.rawValue
        result.programSlotID = slot.id
        result.prescriptionStyleRaw = slot.prescriptionRaw
        result.phase = .load
        result.targetWeightLb = targetLb
        result.plannedWeightLb = plannedLb
        result.plannedSets = sets
        result.plannedReps = reps
        context.insert(result)
        return result
    }

    private static func appendSet(
        _ set: SetEntry,
        to entry: SessionExercise,
        context: ModelContext
    ) {
        context.insert(set)
        entry.sets.append(set)
    }
}
#endif
