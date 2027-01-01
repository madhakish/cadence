import SwiftUI
import SwiftData
import CadenceCore

/// The killer feature. Target → per-side loading in mixed units, or
/// reverse: what's on the bar → total. Big digits, zero ceremony.
struct PlateCalculatorView: View {
    @Query private var gyms: [Gym]
    @Query private var settingsList: [AppSettings]
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title) private var targetSize: CGFloat = 32

    @State private var mode: Mode = .target
    @State private var targetText = ""
    @State private var targetUnit: WeightUnit = .lb
    @State private var bar: Bar = .bar45lb
    @State private var plateStyle: PlateVisualStyle = .steel
    @State private var referenceUnit: WeightUnit = .lb
    @State private var referenceInitialized = false
    @State private var selectedGymName: String?
    @State private var showExpandedBar = false
    @FocusState private var targetFieldFocused: Bool
    // Reverse mode: counts per plate denomination on ONE side.
    @State private var reverseCounts: [String: Int] = [:]
    @State private var reverseOrder: [String] = []

    enum Mode: String, CaseIterable {
        case target = "Target"
        case reverse = "On the bar"
    }

    private var plateTheme: PlateThemeID { gym?.plateTheme ?? .custom }
    private var gym: Gym? {
        gyms.first { $0.name == selectedGymName } ?? gyms.first { $0.isDefault } ?? gyms.first
    }

    private var availablePlates: [Plate] {
        gym?.availablePlates ?? Plate.allStandard
    }

    private var targetLb: Double? {
        guard let value = Double(targetText.replacingOccurrences(of: ",", with: ".")), value > 0 else { return nil }
        return Weight.toLb(value, from: targetUnit)
    }

    private var solution: PlateSolution? {
        guard let targetLb else { return nil }
        return PlateMath.solve(targetLb: targetLb, bar: bar, plates: availablePlates,
                               collarLb: gym?.collarWeightLb ?? 0,
                               policy: gym?.loadingPolicy ?? .closest)
    }

    private var preferredUnit: WeightUnit {
        settingsList.first?.unitDisplay.primaryUnit ?? .lb
    }

    private var reverseRack: [Plate] {
        var seen = Set<Plate>()
        return availablePlates.filter { seen.insert($0).inserted }.sorted()
    }

    private var reversePerSide: [PlateCount] {
        let plateByID = Dictionary(uniqueKeysWithValues: reverseRack.map { ($0.exactKey, $0) })
        return reverseOrder.compactMap { id in
            guard let plate = plateByID[id] else { return nil }
            let count = reverseCounts[id] ?? 0
            return count > 0 ? PlateCount(plate: plate, count: count) : nil
        }
    }

    private var reverseCollarLb: Double { gym?.collarWeightLb ?? 0 }

    private var reverseLoadout: Loadout {
        Loadout(
            bar: bar,
            perSide: reversePerSide,
            collarLb: reverseCollarLb,
            preservesOrder: true
        )
    }

    private var reverseSolution: PlateSolution {
        PlateSolution(loadout: reverseLoadout, targetLb: reverseLoadout.totalLb)
    }

    var body: some View {
        List {
            // Keep the name and picker in one row. A plain List pins a section
            // header over the selected segment when the keyboard moves the list.
            VStack(alignment: .leading, spacing: 12) {
                if let gym {
                    Text(gym.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                Picker("Mode", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
                }
                .pickerStyle(.segmented)
            }
            .accessibilityElement(children: .contain)
            .listRowBackground(Color.clear)

            switch mode {
            case .target: targetSections
            case .reverse: reverseSections
            }

            equipmentSection
            referenceSection
        }
        .listStyle(.plain)
        .themeListBackground()
        .scrollDismissesKeyboard(.immediately)
        .accessibilityIdentifier("plate-calculator-screen")
        .navigationTitle("Plates")
        .navigationBarTitleDisplayMode(.inline)
        .listSectionSpacing(.compact)
        .toolbar {
            #if DEBUG || CADENCE_DIAGNOSTICS
            ToolbarItem(placement: .primaryAction) { MarkIssueButton() }
            #endif
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { targetFieldFocused = false }
                    .accessibilityIdentifier("plate-target-done")
            }
        }
        #if DEBUG || CADENCE_DIAGNOSTICS
        .onAppear { DeveloperRecorder.shared.record(.platesOpened) }
        .onChange(of: mode) { _, mode in
            DeveloperRecorder.shared.record(mode == .target ? .target : .reverse)
        }
        .onChange(of: showExpandedBar) { _, expanded in
            if expanded { DeveloperRecorder.shared.record(.inspected) }
        }
        #endif
        .onAppear {
            if !referenceInitialized { referenceUnit = preferredUnit; referenceInitialized = true }
            if targetText.isEmpty { targetUnit = preferredUnit }
            if selectedGymName == nil { bar = gym?.defaultBar ?? .bar45lb }
        }
        .sheet(isPresented: $showExpandedBar) {
            expandedBarView
        }
    }

    // MARK: - Target mode

    // A scroll starting on a segmented control can change the requested
    // unit mid-drag. Only a completed button tap should change the load.
    private var targetUnits: some View {
        HStack(spacing: 8) {
            ForEach(WeightUnit.allCases, id: \.self) { unit in
                Button {
                    targetUnit = unit
                } label: {
                    Text(unit.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: Theme.bigTap)
                }
                .buttonStyle(ChoiceChipStyle(selected: unit == targetUnit))
                .accessibilityAddTraits(unit == targetUnit ? .isSelected : [])
            }
        }
        .frame(width: dynamicTypeSize.isAccessibilitySize ? nil : 120)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Target unit")
        .accessibilityIdentifier("plate-target-unit")
    }

    @ViewBuilder
    private var targetSections: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout())
        VStack(alignment: .leading, spacing: 12) {
            Text("Requested target")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            layout {
                TextField("0", text: $targetText)
                    .keyboardType(.decimalPad)
                    .font(.figure(scaled: targetSize))
                    .focused($targetFieldFocused)
                    .accessibilityLabel("Requested target")
                    .accessibilityIdentifier("plate-target")
                targetUnits
            }
        }
        .accessibilityElement(children: .contain)

        if let solution {
            Section {
                calculatorLoad(solution, requestedLb: targetLb, unit: targetUnit)
                if let mixed = mixedUnitExplanation(solution.loadout) {
                    Label(mixed, systemImage: "scalemass")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if !solution.satisfiesPolicy {
                    Label("No available stack satisfies this loading policy; showing the closest load.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.callout.bold())
                        .foregroundStyle(Theme.warn)
                }
            } header: {
                pinnedHeader("Load summary")
            }
        }
    }

    // MARK: - Reverse mode

    @ViewBuilder
    private var reverseSections: some View {
        Section {
            calculatorLoad(reverseSolution, requestedLb: nil, unit: .lb)
            if let mixed = mixedUnitExplanation(reverseLoadout) {
                Label(mixed, systemImage: "scalemass")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } header: {
            pinnedHeader("Load summary")
        }

        Section {
            ForEach(reverseRack, id: \.exactKey) { plate in
                let key = plate.exactKey
                Stepper(value: Binding(
                    get: { reverseCounts[key] ?? 0 },
                    set: { setReverseCount($0, for: plate) }
                ), in: 0...12) {
                    HStack {
                        PlateFaceBadge(plateTheme: plateTheme, plate: plate, style: plateStyle)
                        Text(plate.label)
                            .foregroundStyle(plate.unit == .kg ? Theme.accent : .primary)
                        Spacer()
                        let count = reverseCounts[key] ?? 0
                        if count > 0 {
                            Text("× \(count)").bold().monospacedDigit()
                        }
                    }
                }
                .accessibilityLabel("\(plate.label) plates per side")
                .accessibilityValue("\(reverseCounts[key] ?? 0)")
            }
            Button("Clear", role: .destructive) {
                reverseCounts = [:]
                reverseOrder = []
            }
                .frame(minHeight: 44)
        } header: {
            pinnedHeader("Plates on one side")
        }

        if !reversePerSide.isEmpty {
            Section {
                ForEach(Array(reversePerSide.enumerated()), id: \.element.plate.exactKey) { index, plateCount in
                    HStack {
                        Text(plateCount.label)
                            .font(.callout.bold().monospacedDigit())
                        Spacer()
                        Button("Move inward", systemImage: "arrow.up") {
                            moveReversePlate(id: plateCount.plate.exactKey, by: -1)
                        }
                        .labelStyle(.iconOnly)
                        .disabled(index == 0)
                        .frame(minWidth: 44, minHeight: 44)
                        Button("Move outward", systemImage: "arrow.down") {
                            moveReversePlate(id: plateCount.plate.exactKey, by: 1)
                        }
                        .labelStyle(.iconOnly)
                        .disabled(index == reversePerSide.count - 1)
                        .frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityElement(children: .contain)
                }
            } header: {
                pinnedHeader("Sleeve order · inside to outside")
            }
        }
    }

    @ViewBuilder
    private func calculatorLoad(_ solution: PlateSolution, requestedLb: Double?, unit: WeightUnit) -> some View {
        LoadoutTotalView(requestedLb: requestedLb, loadout: solution.loadout, targetUnit: unit)
        BarbellStageView(solution: solution, unit: unit, plateStyle: plateStyle, plateTheme: plateTheme,
                         showsLoadNotes: false, onExpand: { showExpandedBar = true })
        LoadoutContentsView(loadout: solution.loadout, plateStyle: plateStyle, plateTheme: plateTheme)
    }

    /// Keep pinned labels on an opaque canvas as the equipment scrolls beneath.
    private func pinnedHeader(_ title: String) -> some View {
        Text(title)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(Theme.background)
            .listRowInsets(EdgeInsets())
    }

    /// Reference-only plate families — colour, denomination, other-unit
    /// conversion — for recognising what's on the rack. Not inventory: nothing
    /// here reaches the solver; the 55 lb disc is listed for recognition only.
    /// Web twin: `.plate-reference` in views/plates.js.
    private static let referenceKg: [Plate] = [25, 20, 15, 10, 5, 2.5, 2, 1.5, 1.25, 1, 0.5].map { Plate(value: $0, unit: .kg) }
    private static let referenceLb: [Plate] = [55, 45, 35, 25, 10, 5, 2.5].map { Plate(value: $0, unit: .lb) }

    private static func otherUnitLabel(_ plate: Plate) -> String {
        plate.unit == .kg
            ? "\(Weight.trim(Weight.lb(fromKg: plate.value), decimals: 2)) lb"
            : "\(Weight.trim(Weight.kg(fromLb: plate.value), decimals: 2)) kg"
    }

    private var referenceSection: some View {
        Section {
            DisclosureGroup("Plate reference") {
                Picker("Reference unit", selection: $referenceUnit) {
                    Text("Kilograms").tag(WeightUnit.kg)
                    Text("Pounds").tag(WeightUnit.lb)
                }
                .pickerStyle(.segmented)
                Text(referenceUnit == .kg ? "KG · IWF COLOURS / IPF REFERENCE" : "LB · MANUFACTURER CONVENTION")
                    .font(.caption.bold())
                    .tracking(0.7)
                    .foregroundStyle(.secondary)
                ForEach(referenceUnit == .kg ? Self.referenceKg : Self.referenceLb) { plate in
                    HStack(spacing: 12) {
                        PlateFaceBadge(plate: plate, style: .bumper)
                            .scaleEffect(0.8)
                            .frame(width: 42, height: 42)
                        Text(plate.colorToken(for: .bumper).capitalized)
                            .frame(width: 64, alignment: .leading)
                        Text(plate.label)
                            .monospacedDigit()
                        Spacer()
                        Text(Self.otherUnitLabel(plate))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("plate-reference-\(plate.id)")
                }
                Text("IWF colours are shown for kilogram plates; 1.25 kg is an IPF denomination. IPF requires 25 kg red, 20 kg blue and 15 kg yellow; 10 kg and below may be any colour. Pound colours are a manufacturer convention, not IPF rules. Black plates also exist. This reference does not add plates to your gym inventory.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var equipmentSection: some View {
        Section {
            DisclosureGroup("Equipment & loading") {
                Picker("Bar", selection: $bar) {
                    ForEach(Bar.all) { Text($0.label).tag($0) }
                }
                Picker("Plate type", selection: $plateStyle) {
                    ForEach(PlateVisualStyle.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if gyms.count > 1 {
                    Picker("Gym", selection: Binding(
                        get: { gym?.name ?? "" },
                        set: { name in
                            selectedGymName = name
                            if let selected = gyms.first(where: { $0.name == name }) {
                                bar = selected.defaultBar
                            }
                        }
                    )) {
                        ForEach(gyms) { Text($0.name).tag($0.name) }
                    }
                }
                Text("Bar units and plate denominations stay independent. Mixed racks are converted only in the total; the pictured stack always uses the plates actually selected.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func mixedUnitExplanation(_ loadout: Loadout) -> String? {
        let plateUnits = Set(loadout.perSide.map { $0.plate.unit })
        guard plateUnits.count > 1 || plateUnits.contains(where: { $0 != loadout.bar.unit }) else { return nil }
        return "The total includes both pound and kilogram equipment."
    }

    private func setReverseCount(_ count: Int, for plate: Plate) {
        let key = plate.exactKey
        let previous = reverseCounts[key] ?? 0
        #if DEBUG || CADENCE_DIAGNOSTICS
        if previous != count { DeveloperRecorder.shared.record(.countChanged) }
        #endif
        reverseCounts[key] = count
        if previous == 0, count > 0, !reverseOrder.contains(key) {
            reverseOrder.append(key)
        } else if count == 0 {
            reverseOrder.removeAll { $0 == key }
        }
    }

    private func moveReversePlate(id: String, by offset: Int) {
        #if DEBUG || CADENCE_DIAGNOSTICS
        DeveloperRecorder.shared.record(.reordered)
        #endif
        reverseOrder = PlateMath.movedVisiblePlateIDs(
            id: id,
            by: offset,
            storedOrder: reverseOrder,
            visibleOrder: reversePerSide.map(\.plate.exactKey)
        )
    }

    private var expandedBarView: some View {
        let displayedSolution = mode == .target ? solution : reverseSolution
        let requested = mode == .target ? targetLb : nil
        return NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let displayedSolution {
                        BarbellInspectionView(solution: displayedSolution, plateStyle: plateStyle, plateTheme: plateTheme)
                        LoadoutSummaryView(requestedLb: requested, loadout: displayedSolution.loadout, targetUnit: targetUnit,
                                           plateStyle: plateStyle, plateTheme: plateTheme)
                            .padding(.horizontal)

                    }
                }
                .padding(.vertical)
            }
            .navigationTitle("Loaded bar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showExpandedBar = false }
                }
            }
        }
    }
}
