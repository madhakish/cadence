import Foundation
import SwiftData
import CadenceCore

/// Builds a workout session from a program day: main + complementary lifts
/// (planned at the program's current week, barbell mains get a warmup ramp)
/// plus accessories, all tagged so completion advances PROGRAM state.
/// Mirrors web `createSessionFromProgramDay`.
enum ProgramSession {

    enum BuildError: LocalizedError {
        case missingExercise(String)
        var errorDescription: String? {
            switch self {
            case .missingExercise(let name): return "The exercise library is missing \(name). Sync or restore the library, then try again."
            }
        }
    }

    static func make(program: Program, day: ProgramDay, context: ModelContext) throws -> WorkoutSession {
        let allExercises = try context.fetch(FetchDescriptor<Exercise>())
        try ProgramEquipmentService.assertAllowed(program, exercises: allExercises)
        if program.tfhPolicyData != nil { return try TFHSession.make(program: program, context: context) }
        // The performed log backs the honest-base repair (planningBase): a
        // stale stored base must not keep prescribing the plates the lifter
        // already lifted.
        let completedSessions = try context.fetch(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.isCompleted }
        ))

        // Resume, don't duplicate (mirrors web createSessionFromProgramDay):
        // an open session for THIS day at the current position, whose content
        // still matches the plan, is resumed instead of duplicated (issue 17).
        // But a name-only match resurrected STALE snapshots — after editing a
        // day, Start kept returning the pre-edit session (old complementary
        // lift). canResumeSession requires the tag AND the exercise list to
        // match the current plan, so an edited/moved day builds fresh.
        // (Predicate can't read a captured property, so filter in Swift.)
        let programName = program.name
        let programID = program.id
        let openDescriptor = FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { !$0.isCompleted }
        )
        // The gym (and its bar) resolve before the resume check: the honest
        // base labels performed stacks against the bar the session loads.
        let gyms = try context.fetch(FetchDescriptor<Gym>())
        let defaultGym = gyms.first(where: { $0.isDefault }) ?? gyms.first
        let selectedBar = defaultGym?.defaultBar ?? .bar45lb
        let dayNames = day.orderedLifts.map(\.exerciseName) + day.orderedAccessories.map(\.exerciseName)
        // Composition (canResumeSession) is name-blind to the lift/accessory
        // boundary, so a slot-identity check closes the hole a same-named
        // recategorization opens: every entry the open session tied to a slot
        // must point at a slot that still exists, or completion would bank
        // the whole workout history-only. Session-local additions (nil slot
        // id) are untouched. Mirrors web createSessionFromProgramDay.
        let daySlotIDs = Set(day.lifts.map(\.id) + day.accessories.map(\.id))
        if let existing = try context.fetch(openDescriptor).first(where: { s in
            (s.programID == programID || (s.programID == nil && s.programName == programName)) &&
            s.exercises.allSatisfy { entry in
                entry.programSlotID.map(daySlotIDs.contains) ?? true
            } &&
            ProgramProgression.canResumeSession(
                // Missing tag fields → -1 sentinel (never equals a real
                // 1-based cycle/week/day), so ambiguously-tagged legacy
                // sessions build fresh rather than resume (Copilot).
                tagCycle: s.programCycleNumber ?? -1,
                tagWeek: s.programWeek ?? -1,
                tagDayIndex: s.programDayIndex ?? -1,
                cycleNumber: program.cycleNumber, currentWeek: program.currentWeek, dayIndex: day.order,
                sessionPlanNames: s.programPlanNames ?? [],
                dayPlanNames: dayNames) &&
            sessionTargetsMatch(s, program: program, day: day, exercises: allExercises,
                                completedSessions: completedSessions)
        }) { return existing }

        let entryUnit = try context.fetch(FetchDescriptor<AppSettings>()).first?.unitDisplay.primaryUnit ?? .lb
        let session = WorkoutSession(gymID: defaultGym?.id, gymName: defaultGym?.name)
        let barLb = selectedBar.lb
        let phase = CyclePhase(rawValue: program.currentWeek) ?? .volume
        let accessoryPercent = try temporaryAccessoryPercent(
            program: program, context: context
        )
        func neat(_ weightLb: Double, _ exercise: Exercise?, isMain: Bool,
                  phase prescriptionPhase: CyclePhase? = nil) -> Double {
            achievableWeight(weightLb, exercise: exercise, isMain: isMain,
                             gym: defaultGym, bar: selectedBar, stepLb: program.roundingLb,
                             phase: prescriptionPhase)
        }
        session.programID = program.id
        session.programName = program.name
        session.programCycleNumber = program.cycleNumber
        session.programWeek = program.currentWeek
        session.programDayIndex = day.order
        session.programPlanNames = dayNames   // the plan this session is built from
        session.programTemplateID = program.templateID
        context.insert(session)

        // Keep the plan snapshot in authored order for resume. Only the
        // session's presentation order puts the timed warm-up before lifts.
        let warmupID = SessionWarmup.slot(in: day, exercises: allExercises)?.id
        var order = warmupID == nil ? 0 : 1
        var preparedMovementGroups: Set<String> = []

        for (liftIndex, lift) in day.orderedLifts.enumerated() {
            let exercise = try findExercise(named: lift.exerciseName, context: context)
            let loadStep = ProgramEngine.loadStep(programRoundingLb: program.roundingLb,
                                                  exerciseType: exercise.typeRaw)
            let configuration = lift.prescriptionConfiguration(
                movementGroup: exercise.movementGroup, loadable: exercise.supportsLoadableIncrement
            )
            let prescription = ProgramEngine.sessionPrescription(
                for: CycleState(cycleNumber: program.cycleNumber,
                                baseWeightLb: planningBase(for: lift, exercise: exercise,
                                                           program: program,
                                                           sessions: completedSessions),
                                nextPhase: phase, incrementLb: 0),
                programRoundingLb: program.roundingLb,
                exerciseType: exercise.typeRaw,
                movementGroup: exercise.movementGroup,
                role: lift.role,
                focus: program.focus,
                prescriptionStyle: lift.prescription,
                configuration: configuration,
                estimatedMaxLb: lift.estimatedMaxLb,
                // A held cycle moves the needle with volume: the stall the
                // grade recorded adds one set to this volume rotation, with
                // the rotation-wide budget allocated across stalled slots.
                // Pure state, so the Home card computes the identical count.
                addedVolumeSets: volumeFallbackSets(for: lift, program: program)
            )
            let plan = prescription.mainWork
            // Methodology slots prescribe exact loads (a +5/session contract, TM
            // percentages, speed waves) — snap them like main lifts, never
            // through the complementary per-side rounding that would distort
            // the increments.
            let exactLoad = lift.role.rawValue == "main" || lift.prescription.buildsOwnSessionShape
            let weightLb = neat(plan.weightLb, exercise, isMain: exactLoad, phase: phase)
            let entry = SessionExercise(order: order, exercise: exercise)
            entry.exerciseID = exercise.id
            entry.stampBarID(for: exercise, bar: selectedBar)
            entry.programRole = lift.role.rawValue
            entry.programSlotID = lift.id
            entry.plannedWeightLb = weightLb
            entry.targetWeightLb = plan.weightLb
            entry.plannedSets = plan.sets
            entry.plannedReps = plan.reps
            entry.prescriptionStyleRaw = prescription.resolvedStyle.rawValue
            let automaticDrop = (exercise.movementGroup == "squat" || exercise.movementGroup == "hinge") ? 10.0 : 5.0
            entry.fallbackWeightLb = fallbackWeight(
                from: weightLb, exercise: exercise, gym: defaultGym, bar: selectedBar,
                roundingLb: loadStep, dropIncrementLb: lift.dropIncrementLb > 0 ? lift.dropIncrementLb : automaticDrop
            )
            entry.phase = phase
            context.insert(entry)
            session.exercises.append(entry)

            var so = 0
            // A complementary lift that FOLLOWS other work finds the lifter
            // already warm, so two bridging sets are enough. A complementary
            // slot ordered first in the day still ramps fully — nothing has
            // warmed the lifter yet. An explicit per-slot policy always wins.
            let resolvedWarmup: WarmupPolicy = {
                guard lift.warmupPolicy == .automatic else { return lift.warmupPolicy }
                if lift.role == .complementary && liftIndex > 0 { return .short }
                return preparedMovementGroups.contains(exercise.movementGroup) ? .short : .full
            }()
            let blockLoads = prescription.blocks.map {
                neat($0.weightLb, exercise, isMain: exactLoad, phase: phase)
            }
            // When the method opens with a prescribed ramp, build up to its
            // first rung. Warming up to the top set can overshoot that opener.
            let preparationLoad = (prescription.blocks.first?.kind == .ramp
                ? blockLoads.first : blockLoads.max()) ?? weightLb
            if exercise.type == .barbell && resolvedWarmup != .none {
                let fullRamp = WarmupRamp.ramp(
                    workingLb: preparationLoad, barLb: barLb,
                    roundingLb: program.roundingLb,
                    includeEmptyBar: includesEmptyBarWarmup(for: exercise)
                )
                let achievedRamp = achievableWarmups(fullRamp, workingLb: preparationLoad,
                                                     gym: defaultGym, bar: selectedBar, exercise: exercise)
                let ramp = resolvedWarmup == .short ? Array(achievedRamp.suffix(2)) : achievedRamp
                for wu in ramp {
                    insertSet(entry, order: so, weight: wu.weightLb, reps: wu.reps, warmup: true,
                              perSide: false, enteredUnit: entryUnit, targetWeight: wu.weightLb,
                              plannedWeight: wu.weightLb, plannedReps: wu.reps,
                              block: .warmup, context: context)
                    so += 1
                }
            } else if exercise.type == .dumbbell && resolvedWarmup != .none {
                let fullRamp = WarmupRamp.dumbbellRamp(workingLb: preparationLoad, roundingLb: loadStep)
                let ramp = resolvedWarmup == .short ? Array(fullRamp.suffix(2)) : fullRamp
                for wu in ramp {
                    insertSet(entry, order: so, weight: wu.weightLb, reps: wu.reps, warmup: true,
                              perSide: exercise.isUnilateral, enteredUnit: entryUnit,
                              targetWeight: wu.weightLb, plannedWeight: wu.weightLb, plannedReps: wu.reps,
                              block: .warmup, context: context)
                    so += 1
                }
            }
            for (blockIndex, block) in prescription.blocks.enumerated() {
                let achieved = blockLoads[blockIndex]
                let warmupBlock = block.kind == .primer
                // A standard ramp may already end on the exact primer load.
                // Keep only one observable set at that load.
                if warmupBlock, entry.orderedSets.last?.weightLb == achieved { continue }
                for _ in 0..<block.sets {
                    insertSet(entry, order: so, weight: achieved, reps: block.reps,
                              warmup: warmupBlock, perSide: exercise.isUnilateral,
                              enteredUnit: entryUnit, targetWeight: block.weightLb,
                              plannedWeight: achieved, plannedReps: block.reps,
                              block: block.kind, context: context)
                    so += 1
                }
            }
            if !exercise.movementGroup.isEmpty { preparedMovementGroups.insert(exercise.movementGroup) }
            order += 1
        }

        for acc in day.orderedAccessories {
            let exercise = try findExercise(named: acc.exerciseName, context: context)
            let weightLb = neat(acc.weightLb, exercise, isMain: false)
            let isTimed = exercise.type == .timed || exercise.type == .conditioning
            // [INV-RUCK-CARRIES-ITS-LOAD] A programmed ruck or sled is built
            // wearing its load. The slot's own weight wins when the program
            // carries one; otherwise the movement's default pack.
            let carryLb: Double = exercise.type == .conditioning
                && CardioFormat.carriesLoad(exerciseName: exercise.name)
                ? (weightLb > 0 ? weightLb : (CardioFormat.defaultLoadLb(exerciseName: exercise.name) ?? 0))
                : 0
            let isWarmup = acc.id == warmupID
            let entry = SessionExercise(order: isWarmup ? 0 : order, exercise: exercise)
            entry.exerciseID = exercise.id
            entry.stampBarID(for: exercise, bar: selectedBar)
            entry.programRole = "accessory"
            entry.programSlotID = acc.id
            entry.plannedWeightLb = weightLb
            entry.targetWeightLb = acc.weightLb
            let ordinarySets = acc.capacityManaged
                ? max(1, Int((Double(acc.sets) * Double(accessoryPercent) / 100).rounded()))
                : acc.sets
            // Recovery keeps the authored movements familiar without carrying
            // a normal accessory session into the bridge. One easy set per
            // slot is enough exposure; completion deliberately cannot advance
            // its rep/load target (see SessionCompletion).
            let effectiveSets = ProgramProgression.recoveryAccessorySets(
                ordinarySets: ordinarySets, rotation: program.currentWeek
            )
            // The target clamped into the window this slot actually runs on —
            // a bodyweight identity has no load step, so its window top is
            // advisory and the prescription must follow the reps it earned.
            // [INV-CARRY-LOGS-DISTANCE] A carry slot keeps its per-hand load and
            // is built as sets of the default distance: slots hold no distance
            // target yet, and a rep target means nothing for a walk.
            let carryMiles = !isTimed && CardioFormat.logsCarryDistance(exerciseName: exercise.name)
                ? CardioFormat.miles(fromYards: CardioFormat.carryDefaultYards) : nil
            let accessoryReps = carryMiles != nil
                ? 1 : acc.prescribedReps(loadable: exercise.supportsLoadableIncrement)
            entry.plannedSets = effectiveSets
            entry.plannedReps = isTimed ? 1 : accessoryReps
            entry.plannedDurationSeconds = isTimed ? acc.targetSeconds : nil
            context.insert(entry)
            session.exercises.append(entry)
            for i in 0..<effectiveSets {
                insertSet(entry, order: i, weight: isTimed ? carryLb : weightLb, reps: isTimed ? 1 : accessoryReps,
                          warmup: isWarmup, perSide: exercise.isUnilateral, enteredUnit: entryUnit,
                          durationSeconds: isTimed ? acc.targetSeconds : nil, distanceMiles: carryMiles,
                          targetWeight: isTimed ? 0 : acc.weightLb, plannedWeight: isTimed ? 0 : weightLb,
                          plannedReps: isTimed ? 1 : accessoryReps,
                          plannedDurationSeconds: isTimed ? acc.targetSeconds : nil,
                          block: exercise.type == .conditioning ? .conditioning : .work,
                          context: context)
            }
            if !isWarmup { order += 1 }
        }

        return session
    }

    private static func sessionTargetsMatch(
        _ session: WorkoutSession,
        program: Program,
        day: ProgramDay,
        exercises: [Exercise],
        completedSessions: [WorkoutSession]
    ) -> Bool {
        guard let phase = CyclePhase(rawValue: program.currentWeek) else { return false }
        return day.orderedLifts.allSatisfy { lift in
            let exercise = exercises.first { $0.name == lift.exerciseName }
            // The same honest base the builder plans from — an open session
            // built from the stale label must not resume once the repair
            // raises the plan.
            let expected = ProgramEngine.programPlan(
                for: CycleState(cycleNumber: program.cycleNumber,
                                baseWeightLb: planningBase(for: lift, exercise: exercise,
                                                           program: program,
                                                           sessions: completedSessions),
                                nextPhase: phase, incrementLb: 0),
                programRoundingLb: program.roundingLb,
                exerciseType: exercise?.typeRaw,
                movementGroup: exercise?.movementGroup,
                role: lift.role,
                focus: program.focus,
                prescriptionStyle: lift.prescription,
                configuration: lift.prescriptionConfiguration(
                    movementGroup: exercise?.movementGroup ?? "",
                    loadable: exercise?.supportsLoadableIncrement ?? true
                )
            ).weightLb
            if session.exercises.contains(where: {
                $0.programSlotID == lift.id && $0.programRole != lift.role.rawValue
            }) { return false }
            guard let entry = programmedEntry(for: lift, in: session)
            else { return true } // a session-local removal stays removed on resume
            guard let target = entry.targetWeightLb ?? entry.plannedWeightLb else { return false }
            return abs(target - expected) < 0.01
        }
    }

    /// Slot IDs are authoritative while they remain stable. Historical repair
    /// can legitimately replace an invalid/colliding ID, so a single
    /// day-scoped role+exercise match is the safe lineage fallback. Multiple
    /// matches are ambiguous and must never be guessed.
    private static func programmedEntry(
        for lift: ProgramLift,
        in session: WorkoutSession
    ) -> SessionExercise? {
        if let exact = session.exercises.first(where: {
            $0.programSlotID == lift.id && $0.programRole == lift.role.rawValue
        }) {
            return exact
        }
        let lineage = session.exercises.filter {
            $0.programRole == lift.role.rawValue && $0.exercise?.name == lift.exerciseName
        }
        return lineage.count == 1 ? lineage[0] : nil
    }

    private static func temporaryAccessoryPercent(
        program: Program, context: ModelContext
    ) throws -> Int {
        let decisions = try context.fetch(FetchDescriptor<CoachingDecision>(
            sortBy: [SortDescriptor(\.date, order: .reverse)]
        ))
        let value = decisions.first { decision in
            guard decision.programID == program.id, decision.action == .accepted,
                  let override = decision.temporaryAccessoryOverride else { return false }
            return override.cycleNumber == program.cycleNumber
                && override.rotation == program.currentWeek
        }?.temporaryAccessoryOverride?.percent
        return value ?? 100
    }

    /// The most recent completed base-training exposure for this slot: the
    /// volume rotation for wave slots (other rotations prescribe multiples
    /// of the base, so their weights are not comparable), any exposure for
    /// per-exposure styles (their plan is the base every session). For wave
    /// slots the caller scopes the CYCLE: planning reads evidence from
    /// before the cycle being planned (`beforeCycle`) so a cycle's own
    /// possibly-repaired exposure can never feed the repair that produced
    /// it, while the graded advance reads exactly the graded cycle's own
    /// volume work (`inCycle`). Entry matching reuses `programmedEntry`
    /// (slot ID + role, lineage fallback) plus a same-movement check, so a
    /// coaching rotation's renamed slot never inherits the old exercise's
    /// evidence; at-plan selection reuses `SessionCompletion.prescribedWork`
    /// (planned-set window, completed, non-warmup), so user-added bonus rows
    /// never grade a cycle — they surface separately as `bonusLb`, the
    /// planning-only catch-up signal. Returns the heaviest qualifying
    /// working weight and the BAR IT WAS LIFTED UNDER — the physical mass the
    /// planner must use, not whatever bar today's gym defaults to. Nil means no
    /// evidence. Mirrors web `lastVolumeEvidence`.
    /// `bonusLb` is the heaviest completed working set BEYOND the planned-set
    /// window — work the lifter added on purpose. Grading never sees it;
    /// planning treats it as an explicit catch-up signal (honestBase).
    static func lastVolumeEvidence(
        for lift: ProgramLift, program: Program, sessions: [WorkoutSession],
        beforeCycle: Int? = nil, inCycle: Int? = nil
    ) -> (performedLb: Double, bonusLb: Double, barLabelLb: Double)? {
        // The name is a fallback for ID-less legacy sessions only — two
        // programs can share a display name, and a non-nil foreign ID must
        // never feed this program's evidence (mirrors the resume filter).
        let mine = sessions
            .filter { $0.isCompleted && ($0.programID == program.id
                || ($0.programID == nil && $0.programName == program.name)) }
            .sorted { $0.effectiveCompletionDate > $1.effectiveCompletionDate }
        for session in mine {
            if !lift.prescription.advancesPerExposure {
                guard session.programWeek == 1 else { continue }
                if let beforeCycle, (session.programCycleNumber ?? 0) >= beforeCycle { continue }
                if let inCycle, session.programCycleNumber != inCycle { continue }
            }
            guard let entry = programmedEntry(for: lift, in: session),
                  entry.exercise?.name == lift.exerciseName else { continue }
            let top = entry.prescribedWork.map(\.weightLb).max() ?? 0
            guard top > 0 else { continue }
            let candidates = entry.orderedSets.filter {
                !$0.isWarmup && $0.prescriptionBlock.countsAsPrescribedWork
            }
            // A bonus row is capability evidence only if at least one rep
            // actually happened — a failed heavy attempt marked completed
            // proves the opposite of capability.
            let bonus = candidates.dropFirst(entry.plannedSets ?? candidates.count)
                .filter { $0.status == .completed && $0.reps >= 1 }
                .map(\.weightLb).max() ?? 0
            return (top, bonus, (entry.barID.map { Bar.by(id: $0) } ?? .bar45lb).labelLb)
        }
        return nil
    }

    /// The base every planning surface builds `CycleState` from: the stored
    /// base, repaired by `honestBase` when the log proves the last earned
    /// advance moved the label but not the plates (a kg rack solves 215 and
    /// 225 to the identical 2×20 kg stack). Total-bar work only — the repair
    /// reasons about the number as a bar-and-plates stack, which is exactly
    /// the reading machines and dumbbells must never get. Shared by the
    /// session builder, the resume comparison, and every preview surface so
    /// the card, the preview, and the stored prescription agree by
    /// construction. Mirrors web `planningBase`.
    static func planningBase(
        for lift: ProgramLift, exercise: Exercise?, program: Program,
        sessions: [WorkoutSession]
    ) -> Double {
        guard exercise?.loadBasis == .totalBar,
              let evidence = lastVolumeEvidence(
                  for: lift, program: program, sessions: sessions,
                  beforeCycle: lift.prescription.advancesPerExposure ? nil : program.cycleNumber
              ) else { return lift.baseWeightLb }
        // The catch-up a bonus set can arm is the increment this lift's
        // regime currently earns — derived from slot state alone (the
        // base-to-own-max headroom axis), so every surface computes it
        // identically without a history scan.
        let regime = ProgramProgression.progressionRegime(
            estimatedMaxLb: lift.estimatedMaxLb, priorBestMaxLb: 0,
            standingBest: false, baseWeightLb: lift.baseWeightLb
        )
        let catchUp = ProgramProgression.stagedIncrement(
            baseWeightLb: lift.baseWeightLb, focus: program.focus,
            regime: regime, roundingLb: program.roundingLb
        )
        // Catch-up is a CYCLE-slot mechanism: the wave's rollover advance
        // rides the raised plan, so plan and persisted base reconverge. A
        // per-exposure style's own rule (+5/session, Texas pairs) is its
        // methodology contract — overriding it here would prescribe a load
        // its advance never persists, drifting plan from base every session.
        let bonus = lift.prescription.advancesPerExposure ? 0 : evidence.bonusLb
        return ProgramProgression.honestBase(
            baseWeightLb: lift.baseWeightLb,
            lastIncrementLb: lift.lastIncrementLb,
            lastVolumePerformedLb: evidence.performedLb,
            roundingLb: program.roundingLb,
            barLb: evidence.barLabelLb,
            bonusPerformedLb: bonus,
            catchUpIncrementLb: catchUp
        )
    }

    /// The volume-fallback sets this lift carries, with the rotation-wide
    /// added-set budget allocated deterministically: stalled peak-graded
    /// slots in program order (day order, then slot order) receive one set
    /// each until `maximumAddedSetsPerRotation` is spent. Slots whose
    /// resolved style ignores the fallback still hold a rank — that spends
    /// budget conservatively rather than ever exceeding it. Shared by the
    /// session builder and every preview surface so the card and the stored
    /// prescription agree. Mirrors web `volumeFallbackSets`.
    static func volumeFallbackSets(for lift: ProgramLift, program: Program) -> Int {
        let stalled = program.orderedDays.flatMap { day in
            day.orderedLifts.filter { $0.stallCount > 0 && !$0.prescription.advancesPerExposure }
        }
        guard let rank = stalled.firstIndex(where: { $0.id == lift.id }) else { return 0 }
        return ProgramProgression.volumeIncrementSets(
            stallCount: lift.stallCount, stalledRank: rank,
            maximumAddedSetsPerRotation: program.maximumAddedSetsPerRotation
        )
    }

    /// One spelling of the preview pipeline every surface shares: honest
    /// planning base → `ProgramEngine.programPlan` (with volume-fallback
    /// sets) → gym/bar snap. Returns the pre-snap theoretical target
    /// (`raw`, what the overview lists and barbell views annotate) and the
    /// snapped plan the created session will store — so the Home card, the
    /// workout preview, the exercise-detail cycle table, and the stored
    /// prescription agree by construction. `planningBase` and
    /// `addedVolumeSets` are parameters so callers that render several
    /// rotations of one lift compute them once. Mirrors web
    /// `previewProgramPlan` (session.js).
    /// The theoretical half of the pipeline: honest base → programPlan. The
    /// overview lists this directly (it never snaps to a gym's plates).
    static func rawPreviewPlan(
        for lift: ProgramLift, exercise: Exercise?, program: Program,
        phase: CyclePhase, planningBase: Double, addedVolumeSets: Int
    ) -> SessionPlan {
        ProgramEngine.programPlan(
            for: CycleState(cycleNumber: program.cycleNumber, baseWeightLb: planningBase,
                            nextPhase: phase, incrementLb: 0),
            programRoundingLb: program.roundingLb,
            exerciseType: exercise?.typeRaw,
            movementGroup: exercise?.movementGroup,
            role: lift.role,
            focus: program.focus,
            prescriptionStyle: lift.prescription,
            configuration: lift.prescriptionConfiguration(
                movementGroup: exercise?.movementGroup ?? "",
                loadable: exercise?.supportsLoadableIncrement ?? true
            ),
            addedVolumeSets: addedVolumeSets
        )
    }

    static func previewPlan(
        for lift: ProgramLift, exercise: Exercise?, program: Program,
        phase: CyclePhase, planningBase: Double, addedVolumeSets: Int, gym: Gym?
    ) -> (raw: SessionPlan, snapped: SessionPlan) {
        let raw = rawPreviewPlan(
            for: lift, exercise: exercise, program: program, phase: phase,
            planningBase: planningBase, addedVolumeSets: addedVolumeSets
        )
        let weightLb = achievableWeight(
            raw.weightLb, exercise: exercise,
            isMain: lift.role == .main || lift.prescription.buildsOwnSessionShape,
            gym: gym, bar: gym?.defaultBar ?? .bar45lb,
            stepLb: program.roundingLb, phase: phase
        )
        return (raw, SessionPlan(weightLb: weightLb, sets: raw.sets, reps: raw.reps,
                                 phase: raw.phase, cycleNumber: raw.cycleNumber))
    }

    /// Secondary/accessory barbell prescriptions snap to a neat bar-loadable
    /// weight; mains and non-barbell work are left as-is. Shared with HomeView's
    /// preview so the card and the started session agree. Mirrors web `neatProgramWeight`.
    static func neatWeight(_ weightLb: Double, isBarbell: Bool, isMain: Bool, barLb: Double, stepLb: Double) -> Double {
        (!isMain && isBarbell) ? Weight.barLoadable(weightLb, barLb: barLb, stepLb: stepLb) : weightLb
    }

    /// Resolve the prescription to equipment that exists at this gym. Store
    /// the achieved mass for grading and logging; preserve the theoretical
    /// target separately so equipment rounding never invents performed work.
    static func achievableWeight(_ weightLb: Double, exercise: Exercise?, isMain: Bool,
                                 gym: Gym?, bar: Bar, stepLb: Double,
                                 phase: CyclePhase? = nil) -> Double {
        guard exercise?.type == .barbell, weightLb > 0 else { return weightLb }
        let plates = PlateMath.stationPlates(
            preference: exercise?.stationDenomination,
            gymPlates: gym?.availablePlates ?? Plate.allStandard
        )
        let collarLb = gym?.collarWeightLb ?? 0
        let policy = gym?.loadingPolicy ?? .closest
        // A directional or exact policy constrains the original strategy target.
        // Rounding first could turn a 132 lb ceiling into a 135 lb prescription.
        if policy != .closest {
            return PlateMath.solve(targetLb: weightLb, bar: bar, plates: plates,
                                   collarLb: collarLb, policy: policy).loadout.totalLb
        }
        let rounded = neatWeight(weightLb, isBarbell: true, isMain: isMain,
                                 barLb: bar.lb, stepLb: stepLb)
        // Quantize BEFORE solving (epic #155 Stage 3), but only a target that
        // is OFF the program's own load step — that is exactly where change
        // plates sneak in (a percentage, a multiplier, an imported base).
        // A step-aligned number is the program's deliberate arithmetic: the
        // wave multiplier, the deload fraction, and the e1RM feedback loop all
        // read it back, so quantizing it would silently rewrite progression.
        // Erring up while the cycle builds and down on the deload's recovery
        // exposure keeps a progressing lifter off the load they just left.
        // Gym-specific by design — prescription materialization, not
        // capability — and never written back into cursor state.
        let onStep = stepLb > 0
            && abs(rounded / stepLb - (rounded / stepLb).rounded()) < 1e-9
        let quantized = onStep ? rounded : PlateMath.quantize(
            targetLb: rounded, bar: bar, plates: plates, collarLb: collarLb,
            options: .workingSet(bias: phase == .deload ? .down : .up)
        )
        let options = PlateMath.prescriptionOptions(
            targetLb: quantized, bar: bar, plates: plates, collarLb: collarLb,
            preferOverOnTie: phase == .volume
        )
        // The chosen stack's physical mass is the achievable prescription.
        return PlateMath.storedPrescription(
            targetLb: quantized, achievedLb: options.selected.loadout.totalLb,
            barLb: bar.labelLb
        )
    }

    /// Resolve every theoretical warmup against the same rack, collars, and
    /// directional policy as the working prescription. Sparse inventories can
    /// collapse several targets to one load; never store duplicates or an
    /// extra warmup equal to the working weight.
    static func achievableWarmups(_ ramp: [WarmupSet], workingLb: Double,
                                  gym: Gym?, bar: Bar, exercise: Exercise? = nil) -> [WarmupSet] {
        let rackPlates = PlateMath.stationPlates(
            preference: exercise?.stationDenomination,
            gymPlates: gym?.availablePlates ?? Plate.allStandard
        )
        let collarLb = gym?.collarWeightLb ?? 0
        let policy = gym?.loadingPolicy ?? .closest
        var seen: Set<Double> = []
        return ramp.compactMap { warmup in
            let target = policy == .closest ? PlateMath.quantize(
                targetLb: warmup.weightLb, bar: bar, plates: rackPlates,
                collarLb: collarLb, options: .warmup
            ) : warmup.weightLb
            let solution = PlateMath.solve(
                targetLb: target, bar: bar, plates: rackPlates,
                collarLb: collarLb, policy: policy
            )
            let stored = PlateMath.storedPrescription(
                targetLb: target, achievedLb: solution.loadout.totalLb,
                barLb: bar.labelLb
            )
            guard stored < workingLb - 1e-9, seen.insert(stored).inserted else { return nil }
            return WarmupSet(weightLb: stored, reps: warmup.reps)
        }
    }

    /// Back squats and deadlifts start their generated ramp at the first loaded
    /// step. The empty bar remains available for other barbell movements and
    /// every generated set remains editable.
    static func includesEmptyBarWarmup(for exercise: Exercise) -> Bool {
        let key = exercise.name.lowercased().filter { $0.isLetter || $0.isNumber }
        return key != "backsquat" && key != "deadlift"
    }

    static func fallbackWeight(from currentLb: Double, exercise: Exercise?, gym: Gym?, bar: Bar,
                               roundingLb: Double, dropIncrementLb: Double) -> Double {
        let target = ProgramEngine.droppedLoad(
            from: currentLb, roundingLb: roundingLb, barLb: exercise?.type == .barbell ? bar.lb : 0,
            dropIncrementLb: dropIncrementLb
        )
        guard exercise?.type == .barbell else { return target }
        let achieved = PlateMath.solve(
            targetLb: target, bar: bar,
            plates: PlateMath.stationPlates(
                preference: exercise?.stationDenomination,
                gymPlates: gym?.availablePlates ?? Plate.allStandard
            ),
            collarLb: gym?.collarWeightLb ?? 0,
            policy: .under
        ).loadout.totalLb
        return PlateMath.storedPrescription(targetLb: target, achievedLb: achieved, barLb: bar.labelLb)
    }

    private static func insertSet(_ entry: SessionExercise, order: Int, weight: Double, reps: Int, warmup: Bool,
                                  perSide: Bool, enteredUnit: WeightUnit, durationSeconds: Int? = nil,
                                  distanceMiles: Double? = nil,
                                  targetWeight: Double? = nil, plannedWeight: Double? = nil,
                                  plannedReps: Int? = nil, plannedDurationSeconds: Int? = nil,
                                  block: PrescriptionBlockKind = .work,
                                  context: ModelContext) {
        let set = SetEntry(order: order, weightLb: weight, reps: reps, isWarmup: warmup, isPerSide: perSide,
                           enteredUnit: enteredUnit, durationSeconds: durationSeconds,
                           distanceMiles: distanceMiles,
                           loadBasis: entry.exercise?.loadBasis,
                           implementCount: entry.exercise?.resolvedImplementCount ?? 1,
                           targetWeightLb: targetWeight, plannedWeightLb: plannedWeight,
                           plannedReps: plannedReps, plannedDurationSeconds: plannedDurationSeconds,
                           prescriptionBlock: block)
        context.insert(set)
        entry.sets.append(set)
    }

    private static func findExercise(named name: String, context: ModelContext) throws -> Exercise {
        let descriptor = FetchDescriptor<Exercise>(predicate: #Predicate { $0.name == name })
        guard let exercise = try context.fetch(descriptor).first else { throw BuildError.missingExercise(name) }
        return exercise
    }
}

/// The program owns the default. The session owns the selected activity,
/// including its catalog ID, load and measurements.
enum SessionWarmup {
    static func slot(in day: ProgramDay, exercises: [Exercise]) -> ProgramAccessory? {
        day.orderedAccessories.first { slot in
            CardioFormat.warmupActivities.contains(slot.exerciseName) &&
            CardioFormat.isGeneralWarmup(
                hasLifts: !day.lifts.isEmpty,
                type: exercises.first { $0.name == slot.exerciseName }?.typeRaw,
                sets: slot.sets, effort: slot.conditioningEffortRaw, seconds: slot.targetSeconds,
                stepSeconds: slot.durationStepSeconds, capacityManaged: slot.capacityManaged
            )
        }
    }

    static func isWarmup(_ entry: SessionExercise) -> Bool {
        entry.exercise?.type == .conditioning &&
            entry.sets.contains { $0.isWarmup && $0.prescriptionBlock == .conditioning }
    }

    static func canChoose(in session: WorkoutSession, program: Program?) -> Bool {
        guard !session.isCompleted, session.tfhPolicyID == nil,
              let program, program.tfhPolicyData == nil,
              let index = session.programDayIndex, let day = program.day(order: index), !day.lifts.isEmpty,
              session.exercises.allSatisfy({ $0.sets.allSatisfy { $0.status == .planned } })
        else { return false }
        if let entry = session.exercises.first(where: isWarmup) { return entry.sets.count == 1 }
        // An explicitly selected warm-up has no program slot. It is available
        // even on free-weight plans, without changing the plan or its filters.
        // Leave an existing finisher or interval block alone.
        return !session.exercises.contains { $0.exercise?.type == .conditioning }
    }

    static func isChoice(_ exercise: Exercise) -> Bool {
        exercise.type == .conditioning && exercise.isAvailableForProgramming
            && CardioFormat.warmupActivities.contains(exercise.name)
    }

    @MainActor
    static func choose(_ exercise: Exercise, in session: WorkoutSession,
                       program: Program?, context: ModelContext) -> Bool {
        // A set might have been logged from the Watch while the menu was open.
        guard isChoice(exercise), canChoose(in: session, program: program) else { return false }
        // Checkpoint edits left by the details sheet before the choice takes
        // ownership of rollback. A failed checkpoint must leave them editable.
        if context.hasChanges {
            do {
                try context.save()
            } catch {
                PersistenceErrorCenter.shared.message =
                    "Couldn’t save your edits. The warm-up hasn’t changed. Try again.\n\n\(error.localizedDescription)"
                return false
            }
        }
        let entry: SessionExercise
        let set: SetEntry
        if let existing = session.exercises.first(where: isWarmup), let planned = existing.sets.first {
            if existing.exercise?.name == exercise.name { return true }
            entry = existing
            set = planned
            entry.exercise = exercise
            set.distanceMiles = nil
            set.flights = nil
            set.inclinePercent = nil
        } else {
            let ordered = session.orderedExercises
            for (index, item) in ordered.enumerated() { item.order = index + 1 }
            entry = SessionExercise(order: 0, exercise: exercise)
            context.insert(entry)
            session.exercises.append(entry)
            entry.plannedSets = 1
            entry.plannedReps = 1
            entry.plannedDurationSeconds = 600
            set = SetEntry(order: 0, weightLb: 0, reps: 1, isWarmup: true,
                           enteredUnit: ordered.first?.orderedSets.first?.enteredUnit ?? .lb,
                           durationSeconds: 600, plannedReps: 1, plannedDurationSeconds: 600,
                           prescriptionBlock: .conditioning)
            context.insert(set)
            entry.sets.append(set)
        }
        let day = session.programDayIndex.flatMap { program?.day(order: $0) }
        let slot = day?.accessories.first { $0.id == entry.programSlotID }
        let load = CardioFormat.warmupActivityLoad(exercise.name, defaultName: slot?.exerciseName,
                                                  defaultWeightLb: slot?.weightLb ?? 0)
        entry.exerciseID = exercise.id
        // Keep the original prescription and edited duration. Only the
        // actual load belongs to today's activity.
        set.weightLb = load
        set.isPerSide = exercise.isUnilateral
        set.loadBasis = exercise.loadBasis
        set.implementCount = exercise.resolvedImplementCount
        return PersistenceErrorCenter.shared.save(context, operation: "Choosing today’s warm-up")
    }
}

// MARK: - Warmups in an active session

/// Keep the editable prescription and its equipment illustration on the same
/// bar context without discarding status/quality already logged on matching
/// warmup rows.
func synchronizeWarmups(_ entry: SessionExercise, workingLb overrideWorkingLb: Double? = nil,
                                bar: Bar, gym: Gym?, rebuildingForNewEquipment: Bool = false,
                                enteredUnit: WeightUnit, context: ModelContext) {
    let firstWorkingSet = entry.orderedSets.first { !$0.isWarmup }
    // A ramped prescription records its top weight on the exercise. Warmups
    // lead into the first prescribed set, including any edits to that row.
    let preparationLb = firstWorkingSet?.prescriptionBlock == .ramp
        ? firstWorkingSet?.weightLb : entry.plannedWeightLb
    guard let exercise = entry.exercise,
          let workingLb = overrideWorkingLb ?? preparationLb ?? firstWorkingSet?.weightLb,
          workingLb > 0 else { return }
    let existing = entry.orderedSets.filter(\.isWarmup)
    // Work already COMPLETED earlier in the session on this movement with
    // this implement trims the ramp below it (issue #64) — but only while
    // every warmup here is still planned: once one is resolved the ramp is
    // the lifter's record and only its weights refresh. Mirrors web.
    let priorWorkLb: Double? = {
        guard !existing.contains(where: { $0.status != .planned }), let session = entry.session else { return nil }
        return WarmupRamp.priorWorkLb(order: entry.order, movementGroup: exercise.movementGroup,
                                      exerciseType: exercise.typeRaw, in: sessionWork(session))
    }()
    var desired: [WarmupSet]
    if exercise.type == .barbell {
        desired = ProgramSession.achievableWarmups(
            WarmupRamp.ramp(workingLb: workingLb, barLb: bar.lb,
                            roundingLb: ProgramEngine.defaultRoundingLb,
                            includeEmptyBar: ProgramSession.includesEmptyBarWarmup(for: exercise),
                            priorWorkLb: priorWorkLb),
            workingLb: workingLb, gym: gym, bar: bar, exercise: exercise)
    } else if exercise.type == .dumbbell && entry.programRole == LiftRole.main.rawValue {
        desired = WarmupRamp.dumbbellRamp(workingLb: workingLb,
                                          roundingLb: ProgramEngine.loadStep(
                                            programRoundingLb: ProgramEngine.defaultRoundingLb,
                                            exerciseType: exercise.typeRaw))
    } else {
        return
    }
    // A programmed entry was built under a resolved warmup policy — full
    // ramp, two bridging sets for a complementary lift, or none — possibly
    // refined by the user's own row edits. Resync refreshes the warmup
    // WEIGHTS for the new bar/gym/working weight without changing how many
    // warmups the plan owns (suffix keeps the steps nearest the working
    // weight); it must never re-inflate a deliberately short — or deliberately
    // EMPTY — ramp: a programmed entry with zero warmups keeps zero, matching
    // web. Manually added exercises still grow a full ramp as before.
    //
    // An EQUIPMENT-changing swap is the exception: the old ramp described a
    // different implement, so its length carries no intent about the new one,
    // and a lift that had no ramp at all (a machine or band slot) must be able
    // to gain one when it becomes a barbell.
    if entry.programRole != nil, !rebuildingForNewEquipment {
        desired = Array(desired.suffix(existing.count))
    }
    var rebuilt: [SetEntry] = []
    for (index, target) in desired.enumerated() {
        if index < existing.count {
            // Resync refreshes rows still PLANNED; a completed or skipped
            // warmup is the athlete's performed record and its weight/reps
            // are never reinterpreted against new equipment.
            if existing[index].status == .planned {
                existing[index].weightLb = target.weightLb
                existing[index].reps = target.reps
            }
            rebuilt.append(existing[index])
        } else {
            let set = SetEntry(order: index, weightLb: target.weightLb, reps: target.reps,
                               isWarmup: true, enteredUnit: enteredUnit,
                               loadBasis: exercise.loadBasis,
                               implementCount: exercise.resolvedImplementCount,
                               targetWeightLb: target.weightLb,
                               plannedWeightLb: target.weightLb,
                               plannedReps: target.reps,
                               prescriptionBlock: .warmup)
            context.insert(set)
            rebuilt.append(set)
        }
    }
    if existing.count > desired.count {
        // Only surplus PLANNED rows are dropped; performed rows survive the
        // shrink — deleting logged work is never a resync's job.
        for set in existing.dropFirst(desired.count) {
            if set.status == .planned { context.delete(set) } else { rebuilt.append(set) }
        }
    }
    let working = entry.orderedSets.filter { !$0.isWarmup }
    entry.sets = rebuilt + working
    for (index, set) in entry.sets.enumerated() { set.order = index }
}

/// What each entry has already lifted, in the shape `WarmupRamp.priorWorkLb`
/// reads: completed working loads only — planned and skipped sets, and
/// warmups, prepared nobody. Mirrors web `sessionWork`.
private func sessionWork(_ session: WorkoutSession) -> [WarmupRamp.SessionWork] {
    session.orderedExercises.map { entry in
        WarmupRamp.SessionWork(order: entry.order,
                               movementGroup: entry.exercise?.movementGroup ?? "",
                               exerciseType: entry.exercise?.typeRaw ?? "",
                               completedWorkLbs: entry.workingSets.map(\.weightLb))
    }
}
