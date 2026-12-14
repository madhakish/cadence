import SwiftUI
import CadenceCore

/// One rack-resolution path for native callers. The resulting `PlateSolution`
/// is the only value `BarbellView` accepts, so station units, mixed inventory,
/// collars, and loading policy cannot drift inside the presentation layer.
func authoritativePlateSolution(
    targetLb: Double,
    fallbackUnit: WeightUnit,
    bar: Bar,
    gym: Gym?,
    stationDenomination: WeightUnit? = nil
) -> PlateSolution {
    let fallback = fallbackUnit == .kg ? Plate.standardKg : Plate.standardLb
    let rack = PlateMath.stationPlates(
        preference: stationDenomination,
        gymPlates: gym?.availablePlates ?? fallback
    )
    return PlateMath.solveLoad(
        weightLb: targetLb,
        bar: bar,
        plates: rack,
        collarLb: gym?.collarWeightLb ?? 0,
        policy: gym?.loadingPolicy ?? .closest
    )
}

/// The accompanying row owns the spoken and Dynamic Type denomination.
struct PlateFaceBadge: View {
    let plateTheme: PlateThemeID
    let plate: Plate
    let style: PlateVisualStyle

    // Older callers request exact digits explicitly. The photographed key
    // now preserves them in every presentation.
    init(plateTheme: PlateThemeID = .custom, plate: Plate, style: PlateVisualStyle,
         exactDenomination _: Bool = true) {
        self.plateTheme = plateTheme
        self.plate = plate
        self.style = style
    }

    var body: some View {
        PlateFaceArtwork(plate: plate, theme: plateTheme, style: style)
            .frame(width: 52, height: 52)
            .accessibilityHidden(true)
    }
}

/// Renders the solver's exact stack in the barbell studio.
/// `presentation` is chosen by the SURFACE (a set row vs the current set's
/// stage); `emphasis` is the state and changes only opacity — never geometry,
/// order, or labels.
struct BarbellView: View {
    enum Presentation: Equatable { case compactSide, fullBar }
    enum Emphasis: Equatable { case current, standard, muted }
    let solution: PlateSolution
    var plateStyle: PlateVisualStyle = .steel
    var plateTheme: PlateThemeID = .custom
    var presentation: Presentation = .compactSide
    var emphasis: Emphasis = .standard
    var showsReadout = true

    static func minimumLegibleWidth(for loadout: Loadout, style: PlateVisualStyle, theme: PlateThemeID = .custom) -> CGFloat {
        CGFloat(max(320, BarbellScene(loadout: loadout, style: style, exploded: false, theme: theme).width * 1.2))
    }

    var body: some View {
        let scene = BarbellScene(loadout: solution.loadout, style: plateStyle, exploded: false, theme: plateTheme)
        // The studio renders the real bar on the platform: straight ahead for
        // a set row, three-quarter for the stage. One scene behind every view.
        let shot: StudioShot = presentation == .compactSide ? .row : .hero
        let artwork = StudioImage(loadout: solution.loadout, style: plateStyle, theme: plateTheme, shot: shot)
            .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
            .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 4) {
            if presentation == .fullBar {
                artwork.aspectRatio(16 / 9, contentMode: .fit)
                    .frame(maxHeight: 220)
            } else {
                artwork.frame(height: presentation == .compactSide ? 84 : nil)
            }
            if showsReadout && !solution.loadout.perSide.isEmpty {
                PlateStackReadout(loadout: solution.loadout)
            }
            if presentation == .compactSide {
                RackLoadCaption(solution: solution)
            }
        }
        .opacity(emphasis == .muted ? 0.85 : 1)
        .accessibilityLabel("Assembled bar, \(Weight.both(lb: solution.loadout.totalLb))")
        .accessibilityChildren { Self.plateChildren(scene: scene, loadout: solution.loadout) }
    }

    /// Every plate as its own element, each side from the collar outward, then
    /// the bar-only or collar note — the same order web's focusable plate
    /// groups take. Shared with the photographic inspector.
    @ViewBuilder
    static func plateChildren(scene: BarbellScene, loadout: Loadout, exactDenominations: Bool = false) -> some View {
        ForEach([-1, 1], id: \.self) { side in
            ForEach(scene.discs.filter { $0.side == side }.sorted { $0.index < $1.index }, id: \.index) { disc in
                Text(exactDenominations
                         ? "\(inspectionPlateLabel(disc.plate)) plate, \(disc.index + 1) from inside, \(side < 0 ? "left" : "right") side"
                         : disc.accessibilityLabel)
                    .accessibilityIdentifier("barbell-plate-\(side < 0 ? "left" : "right")-\(disc.index)")
            }
        }
        if loadout.perSide.isEmpty {
            Text(loadout.collarLb > 0 ? "Bar + collars" : "Bar only")
        } else if loadout.collarLb > 0 {
            Text("Collars, \(Weight.both(lb: loadout.collarLb)) total")
        }
    }
}

/// Names the stack shown when the current rack cannot match the set total.
struct RackLoadCaption: View {
    let solution: PlateSolution

    var body: some View {
        let shown = Weight.both(lb: solution.loadout.totalLb)
        if shown != Weight.both(lb: solution.targetLb) {
            Text("Rack load \(shown)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.warn)
        }
    }
}

/// A screen-size denomination for every position on each mirrored sleeve.
/// The edge-on artwork is a load-order map, and cannot fit full-size text on
/// the physical face at phone width. This readout never scales with the map.
private struct PlateStackReadout: View {
    let loadout: Loadout

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Text("Each side · inside → outside")
                    .foregroundStyle(.secondary)
                ForEach(Array(loadout.perSide.flatMap { Array(repeating: $0.plate, count: max(0, $0.count)) }.enumerated()), id: \.offset) { index, plate in
                    Text(plate.label)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
                        .accessibilityLabel("\(plate.label) plate, \(index + 1) from inside, each side")
                }
            }
            .font(.subheadline)
            .fixedSize(horizontal: true, vertical: false)
        }
        .accessibilityIdentifier("barbell-plate-readout")
        .accessibilityHidden(true)
    }
}

/// Always offers inspection, even when a typical stack fits the phone.
struct BarbellStageView: View {
    let solution: PlateSolution
    let unit: WeightUnit
    var plateStyle: PlateVisualStyle = .steel
    var plateTheme: PlateThemeID = .custom
    var caption = "Mirrored stack · counts are per side"
    var showsLoadNotes = true
    var onExpand: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let onExpand {
                BarbellView(solution: solution, plateStyle: plateStyle, plateTheme: plateTheme, presentation: .fullBar)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onExpand)
                Button(action: onExpand) {
                    Label("Inspect bar", systemImage: "arrow.up.right")
                        .labelStyle(.titleAndIcon)
                        .font(.callout.bold())
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(.primary)
                .accessibilityLabel(solution.loadout.perSide.isEmpty ? "Inspect bar" : "Inspect loaded bar and explode plates")
                .accessibilityIdentifier("expand-loaded-bar")
            } else {
                BarbellView(solution: solution, plateStyle: plateStyle, plateTheme: plateTheme, presentation: .fullBar)
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
            if showsLoadNotes && abs(solution.deviationLb) > 0.01 {
                Text("Difference: \(solution.deviationLb > 0 ? "+" : "")\(Weight.trim(solution.deviationLb, decimals: 2)) lb")
                    .font(.caption.bold()).foregroundStyle(Theme.warn)
            } else if showsLoadNotes && !solution.satisfiesPolicy {
                Text("Closest available · policy not exact").font(.caption.bold()).foregroundStyle(Theme.warn)
            }
        }
    }
}

/// Shared by calculator, workout, and contextual exercise sheets.
struct BarbellInspectionView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var captionSize: CGFloat = 14
    let solution: PlateSolution
    var plateStyle: PlateVisualStyle = .steel
    var plateTheme: PlateThemeID = .custom
    @State private var exploded = false

    private var hasPlates: Bool { !solution.loadout.perSide.isEmpty }

    private var inspectionHint: String {
        exploded
            ? "The near sleeve's plates are slid out. Both sides are mirrored. Tap to assemble."
            : "The whole loaded bar. Tap to slide the plates out and inspect each one."
    }

    var body: some View {
        let scene = BarbellScene(loadout: solution.loadout, style: plateStyle, exploded: exploded, theme: plateTheme)
        let layout = BarbellInspector.layout(loadout: solution.loadout, style: plateStyle, explode: exploded ? 1 : 0, theme: plateTheme)
        let captionScale = max(1, captionSize / 14)
        // Grow both dimensions with the captions. Widening alone either clips
        // the plates or forces the camera back until enlarged captions overlap.
        let reference = PhotographicBar.referenceSize
        VStack(alignment: .leading, spacing: 12) {
            let artwork = Color.clear
                .aspectRatio(reference.width / reference.height, contentMode: .fit)
                .frame(height: exploded ? 300 * captionScale : nil)
                .frame(maxWidth: .infinity)
                .overlay {
                    GeometryReader { proxy in
                        let minimum = BarbellInspector.minimumWidth(layout: layout, viewportWidth: Double(proxy.size.width), exploded: exploded)
                        let width = exploded ? max(proxy.size.width, CGFloat(minimum) * captionScale) : proxy.size.width
                        ScrollView(.horizontal, showsIndicators: exploded && width > proxy.size.width) {
                            BarbellSceneView(loadout: solution.loadout, plateStyle: plateStyle, plateTheme: plateTheme,
                                             exploded: exploded)
                                .frame(width: width, height: proxy.size.height)
                                .contentShape(Rectangle())
                                .onTapGesture { toggle() }
                                .allowsHitTesting(hasPlates)
                        }
                        .scrollDisabled(!exploded || width <= proxy.size.width)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.cornerRadius))
            if hasPlates {
                artwork
                    .accessibilityIdentifier("barbell-inspection-artwork")
                    .accessibilityLabel("\(exploded ? "Exploded" : "Assembled") bar, \(Weight.both(lb: solution.loadout.totalLb))")
                    .accessibilityHint(inspectionHint)
                    .accessibilityChildren { BarbellView.plateChildren(scene: scene, loadout: solution.loadout, exactDenominations: true) }
                Button(action: toggle) {
                    Label(exploded ? "Assemble bar" : "Explode plates",
                          systemImage: exploded ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                        .font(.callout.bold())
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(exploded ? "Assemble bar" : "Explode plates")
                .accessibilityValue(exploded ? "Exploded" : "Assembled")
                .accessibilityIdentifier("barbell-explode-toggle")
            } else {
                artwork
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("barbell-inspection-artwork")
                    .accessibilityLabel("Assembled bar, \(Weight.both(lb: solution.loadout.totalLb))")
                    .accessibilityAddTraits(.isImage)
            }
            if !solution.satisfiesPolicy {
                Label("Closest available · policy not exact", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.warn)
            }
        }
        .padding(.horizontal)
    }

    private func toggle() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: Theme.shortMotion)) { exploded.toggle() }
    }
}

/// The one totals composition used anywhere Cadence explains a solved or
/// entered bar — the calculator, the current set, the exercise pane, the
/// workout preview. What was achieved, pounds first, kilograms after; how far
/// from what was asked; which bar and what is on each side; and one cell per
/// plate family so the rack is readable at a glance. Web twin:
/// `loadoutSummary` in barbell.js.
struct LoadoutSummaryView: View {
    let requestedLb: Double?
    let loadout: Loadout
    var targetUnit: WeightUnit = .lb
    var plateStyle: PlateVisualStyle = .steel
    var plateTheme: PlateThemeID = .custom

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LoadoutTotalView(requestedLb: requestedLb, loadout: loadout, targetUnit: targetUnit)
            Divider()
            LoadoutContentsView(loadout: loadout, plateStyle: plateStyle, plateTheme: plateTheme)
        }
    }
}

struct LoadoutTotalView: View {
    let requestedLb: Double?
    let loadout: Loadout
    var targetUnit: WeightUnit = .lb
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// The achieved total keeps its display proportion and follows Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var totalSize: CGFloat = 40

    private func targetWeight(_ lb: Double) -> String {
        let value = targetUnit == .kg ? Weight.kg(fromLb: lb) : lb
        return "\(Weight.trim(value, decimals: 2)) \(targetUnit.rawValue)"
    }

    private var differenceLb: Double? {
        guard let requestedLb else { return nil }
        let difference = loadout.totalLb - requestedLb
        return abs(difference) >= Weight.toLb(0.005, from: targetUnit) ? difference : nil
    }

    var body: some View {
        let summaryLayout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top))
        summaryLayout {
            VStack(alignment: .leading, spacing: 4) {
                Text("ACHIEVED WITH BAR")
                    .font(.caption.bold())
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                let totalsLayout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 10))
                totalsLayout {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Weight.trim(loadout.totalLb))
                            .font(.figure(scaled: totalSize))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                        Text("lb")
                            .font(.system(size: totalSize * 0.5))
                            .foregroundStyle(.secondary)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(Weight.trim(Weight.kg(fromLb: loadout.totalLb)))
                            .font(.figure(scaled: totalSize * 0.6))
                            .foregroundStyle(.secondary)
                        Text("kg")
                            .font(.system(size: totalSize * 0.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 8) }
            if let requestedLb, let differenceLb {
                let sign = differenceLb > 0 ? "+" : ""
                VStack(alignment: dynamicTypeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                    if abs(differenceLb) > PlateMath.toleranceLb {
                        Text("Off target").font(.caption.bold()).foregroundStyle(Theme.warn)
                    }
                    Text("\(sign)\(targetWeight(differenceLb))")
                        .font(.callout.bold().monospacedDigit())
                        .foregroundStyle(abs(differenceLb) > 0.01 ? Theme.warn : .secondary)
                    Text("from \(targetWeight(requestedLb))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
        .accessibilityIdentifier("loadout-achieved-total")
    }

    private var accessibilitySummary: String {
        var parts = ["Achieved total, bar included, \(Weight.both(lb: loadout.totalLb))"]
        if let requestedLb, let differenceLb {
            if abs(differenceLb) > PlateMath.toleranceLb { parts.append("Off target") }
            let sign = differenceLb > 0 ? "plus" : "minus"
            parts.append("from \(targetWeight(requestedLb)), \(sign) \(targetWeight(abs(differenceLb)))")
        }
        return parts.joined(separator: ", ")
    }
}

struct LoadoutContentsView: View {
    let loadout: Loadout
    var plateStyle: PlateVisualStyle = .steel
    var plateTheme: PlateThemeID = .custom
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var perSideText: String {
        loadout.perSide.isEmpty
            ? (loadout.collarLb > 0 ? "Bar + collars" : "Bar only")
            : "\(loadout.perSideLabel) / side"
    }

    private struct Cell: Identifiable {
        let id: String
        let plate: Plate?
        let count: String
        let kind: String
    }

    /// One cell per denomination, counting both sleeves, then the collars.
    private var cells: [Cell] {
        var result = loadout.perSide.map { count in
            Cell(id: count.plate.exactKey,
                 plate: count.plate,
                 count: "\(count.count * 2) × \(count.plate.label)",
                 kind: PlateGeometry.familyLabel(PlateTheme.family(count.plate, theme: plateTheme, style: plateStyle)))
        }
        if loadout.collarLb > 0 {
            result.append(Cell(id: "collars", plate: nil, count: "2 collars",
                               kind: "\(Weight.trim(loadout.collarLb)) lb total"))
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let equipmentLayout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            equipmentLayout {
                Text(loadout.bar.label)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                Text(perSideText)
                    .font(.body.bold().monospacedDigit())
                    .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .leading : .trailing)
            }
            .accessibilityElement(children: .combine)

            if !cells.isEmpty {
                Text("Both sides")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                LazyVGrid(columns: dynamicTypeSize.isAccessibilitySize
                          ? [GridItem(.flexible())]
                          : [GridItem(.adaptive(minimum: 138), spacing: 8)], spacing: 8) {
                    ForEach(cells) { cell in
                        LoadoutCell(cell: cell, style: plateStyle, theme: plateTheme)
                    }
                }
            }
        }
    }

    private struct LoadoutCell: View {
        let cell: Cell
        let style: PlateVisualStyle
        let theme: PlateThemeID

        var body: some View {
            HStack(spacing: 8) {
                if let plate = cell.plate {
                    PlateFaceBadge(plateTheme: theme, plate: plate, style: style)
                        .scaleEffect(0.5)
                        .frame(width: 26, height: 26)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(cell.count)
                        .font(.callout.bold().monospacedDigit())
                        .fixedSize(horizontal: false, vertical: true)
                    Text(cell.kind)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: Theme.cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: Theme.cornerRadius).stroke(Theme.hairline, lineWidth: 0.5))
            .accessibilityElement(children: .combine)
        }
    }
}
// Colour(hex:) comes from Theme.swift; the plate hex values come from CadenceCore.
