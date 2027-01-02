import SwiftUI
import SwiftData
import CadenceCore

/// Read-only preview of a program day from the Today card: every lift with
/// its full prescription and every accessory, WITHOUT creating a session —
/// the prominent Start button up top is what commits. Mirrors the same
/// preview math as the Today card (ProgramEngine.plan + neat snapping), so
/// the preview and the started session never disagree.
struct WorkoutPreviewView: View {
    let program: Program
    let day: ProgramDay
    let onStart: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var plateDetail: PreviewPlateDetail?

    private struct PreviewPlateDetail: Identifiable {
        let id = UUID()
        let solution: PlateSolution
        let style: PlateVisualStyle
        var theme: PlateThemeID = .custom
        let requestedLb: Double
    }

    @Query private var exercises: [Exercise]
    @Query private var gyms: [Gym]
    @Query private var settingsList: [AppSettings]
    @Query(filter: #Predicate<WorkoutSession> { $0.isCompleted })
    private var completedSessions: [WorkoutSession]

    private var defaultGym: Gym? { gyms.first { $0.isDefault } ?? gyms.first }
    private var unitDisplay: UnitDisplay { settingsList.unitDisplay }
    private var phase: CyclePhase { CyclePhase(rawValue: program.currentWeek) ?? .volume }

    /// The shared preview pipeline — the preview and the started session
    /// must never disagree.
    private func previewPlans(for lift: ProgramLift, exercise: Exercise?) -> (raw: SessionPlan, snapped: SessionPlan) {
        ProgramSession.previewPlan(
            for: lift, exercise: exercise, program: program, phase: phase,
            planningBase: ProgramSession.planningBase(
                for: lift, exercise: exercise, program: program, sessions: completedSessions
            ),
            addedVolumeSets: ProgramSession.volumeFallbackSets(for: lift, program: program),
            gym: defaultGym
        )
    }

    private var stacksLiftHeader: Bool { dynamicTypeSize.isAccessibilitySize || unitDisplay == .both }

    private var liftHeaderLayout: AnyLayout {
        stacksLiftHeader
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 8) {
                    // Position, not phase: this header sits above slots whose
                    // prescriptions may have nothing to do with each other, so
                    // the phase name belongs on the slots it describes.
                    // The text beside it already reads the rotation aloud.
                    RotationGlyph(week: program.currentWeek)
                        .accessibilityHidden(true)
                    Text("\(program.name) · Cycle \(program.cycleNumber) · \(ProgramEngine.rotationLabel(rotation: program.currentWeek))")
                        .font(.caption.bold())
                        .foregroundStyle(Theme.accent)
                    Spacer()
                }
            }

            let warmup = program.tfhPolicyData == nil ? SessionWarmup.slot(in: day, exercises: exercises) : nil
            let remaining = day.orderedAccessories.filter { $0.id != warmup?.id }
            if let warmup {
                Section("Warm-up") {
                    let name = CardioFormat.warmupActivityLabel(warmup.exerciseName)
                    Label("\(name) · \(CardioFormat.durationLabel(seconds: warmup.targetSeconds))",
                          systemImage: "figure.walk")
                    Text("Choose a different activity when you start this workout.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }

            Section("Lifts") {
                if program.tfhPolicyData != nil {
                    ForEach(day.orderedLifts) { lift in
                        TFHSlotPlanView(program: program, slotID: lift.id, name: lift.exerciseName)
                    }
                } else {
                ForEach(day.orderedLifts) { lift in
                    let exercise = exercises.first { $0.name == lift.exerciseName }
                    let (target, plan) = previewPlans(for: lift, exercise: exercise)
                    VStack(alignment: .leading, spacing: 8) {
                        liftHeaderLayout {
                            NavigationLink {
                                ExerciseDetailByNameView(name: lift.exerciseName)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(lift.exerciseName).font(.display(.headline))
                                    SlotPrescriptionBadge(
                                        lift: lift, rotation: program.currentWeek,
                                        movementGroup: exercise?.movementGroup,
                                        focus: program.focus
                                    )
                                }
                            }
                            .buttonStyle(.plain)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            VStack(alignment: stacksLiftHeader ? .leading : .trailing, spacing: 2) {
                                Text(unitDisplay.format(lb: plan.weightLb) + (exercise?.loadBasis.shortSuffix ?? ""))
                                    .font(.figure(.title3))
                                Text("\(plan.sets) × \(plan.reps)")
                                    .font(.callout.monospacedDigit())
                                if abs(target.weightLb - plan.weightLb) > 0.01 {
                                    Text("Program target \(unitDisplay.format(lb: target.weightLb))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .accessibilityElement(children: .combine)
                        }
                        if let exercise, plan.weightLb > 0 {
                            if exercise.type == .barbell, exercise.loadBasis == .totalBar {
                                let bar = defaultGym?.defaultBar ?? .bar45lb
                                let solution = authoritativePlateSolution(
                                    targetLb: plan.weightLb,
                                    fallbackUnit: unitDisplay.primaryUnit,
                                    bar: bar,
                                    gym: defaultGym,
                                    stationDenomination: exercise.stationDenomination
                                )
                                let style: PlateVisualStyle = exercise.movementGroup == "olympic" ? .bumper : .steel
                                let theme = defaultGym?.plateTheme ?? .custom
                                BarbellStageView(solution: solution, unit: unitDisplay.primaryUnit, plateStyle: style, plateTheme: theme) {
                                    plateDetail = PreviewPlateDetail(solution: solution, style: style, theme: theme, requestedLb: target.weightLb)
                                }
                                Text("\(solution.loadout.perSideLabel) / side")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            } else if exercise.type == .dumbbell, exercise.loadBasis == .perImplement {
                                DumbbellView(weightLb: plan.weightLb, unit: unitDisplay.primaryUnit)
                            }
                        }
                    }
                }
            }

            }
            if program.tfhPolicyData != nil {
                Section("Accessories") {
                    ForEach(day.orderedAccessories) { acc in
                        TFHSlotPlanView(program: program, slotID: acc.id, name: acc.exerciseName)
                    }
                }
            } else if !remaining.isEmpty {
                Section("Accessories") {
                    ForEach(remaining) { acc in
                        let exercise = exercises.first(where: { $0.name == acc.exerciseName })
                        let type = exercise?.type
                        let isTimed = type == .timed || type == .conditioning
                        let accReps = acc.prescribedReps(
                            loadable: exercise?.supportsLoadableIncrement ?? true
                        )
                        let sets = ProgramProgression.recoveryAccessorySets(
                            ordinarySets: acc.sets, rotation: program.currentWeek
                        )
                        // [INV-CARRY-LOGS-DISTANCE] "3 × 40 yd @ 50 lb each".
                        let volume = CardioFormat.logsCarryDistance(exerciseName: acc.exerciseName)
                            ? "\(sets) × \(CardioFormat.carryDistanceLabel(yards: CardioFormat.carryDefaultYards, isPerSide: exercise?.isUnilateral ?? false))"
                            : "\(sets)×\(accReps)"
                        HStack {
                            NavigationLink {
                                ExerciseDetailByNameView(name: acc.exerciseName)
                            } label: {
                                Text(acc.exerciseName).font(.subheadline)
                            }
                            .buttonStyle(.plain)
                            Spacer()
                            Text(isTimed
                                 ? "\(sets) × \(CardioFormat.durationLabel(seconds: acc.targetSeconds))"
                                 : (acc.weightLb > 0
                                    ? "\(volume) @ \(unitDisplay.format(lb: acc.weightLb))\(exercise?.loadBasis.shortSuffix ?? "")"
                                    : volume))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle(ProgramProgression.workoutDayLabel(name: day.name, rotation: program.currentWeek))
        .navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("workout-preview-screen")
        .sheet(item: $plateDetail) { detail in
            NavigationStack {
                ScrollView {
                    BarbellInspectionView(solution: detail.solution, plateStyle: detail.style, plateTheme: detail.theme)
                    LoadoutSummaryView(requestedLb: detail.requestedLb, loadout: detail.solution.loadout, plateStyle: detail.style, plateTheme: detail.theme)
                        .padding(.horizontal)
                }
                .navigationTitle("Loaded bar")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { plateDetail = nil }
                    }
                }
            }
        }
        // Start lives up top, pinned — browsing the workout never scrolls it away.
        .safeAreaInset(edge: .top, spacing: 0) {
            Button(action: onStart) {
                Label("Start \(ProgramProgression.workoutDayLabel(name: day.name, rotation: program.currentWeek))", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 40)
            }
            .primaryActionStyle()
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(.bar)
        }
    }
}
