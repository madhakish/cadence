import CadenceCore
import SwiftUI
import UIKit

/// DEBUG-only visual QA for the barbell studio: renders a fixed matrix of
/// loadouts × themes × shots with the production renderer, writes each PNG
/// to tmp/render-lab, and shows them. Launched by
/// `--render-lab`; Release builds never reach it.
enum RenderLab {
    static var isRequested: Bool {
#if DEBUG
        ProcessInfo.processInfo.arguments.contains("--render-lab")
#else
        false
#endif
    }

    struct Item {
        let name: String
        let request: StudioRenderer.Request
    }

    static var framingOnly: Bool { ProcessInfo.processInfo.arguments.contains("--studio-framing-proof") }
    static var framingLoadout: Loadout {
        Loadout(bar: .bar45lb, perSide: [PlateCount(plate: Plate(value: 45, unit: .lb), count: 5)], collarLb: 0)
    }

    static let collaredMixed = Loadout(bar: .bar15kg, perSide: [
        PlateCount(plate: Plate(value: 20, unit: .kg), count: 1),
        PlateCount(plate: Plate(value: 1.125, unit: .kg), count: 1),
        PlateCount(plate: Plate(value: 1.125, unit: .lb), count: 1),
    ], collarLb: 2, preservesOrder: true)

    static var matrix: [Item] {
        func lb(_ v: Double) -> Plate { Plate(value: v, unit: .lb) }
        func kg(_ v: Double) -> Plate { Plate(value: v, unit: .kg) }
        func load(_ bar: Bar, _ plates: [Plate], collar: Double = 0) -> Loadout {
            Loadout(bar: bar, perSide: plates.map { PlateCount(plate: $0, count: 1) }, collarLb: collar, preservesOrder: true)
        }
        let squat115 = load(.bar45lb, [lb(35)])
        let press100 = load(.bar45lb, [lb(25), lb(2.5)])
        let lb225 = load(.bar45lb, [lb(45), lb(45)])
        let lb315 = load(.bar45lb, [lb(45), lb(45), lb(45)])
        let mixed = load(.bar45lb, [lb(45), lb(25), lb(10), lb(5), lb(2.5)])
        let kgs = load(.bar20kg, [kg(25), kg(20), kg(10), kg(2.5), kg(1.25)])
        let collared = load(.bar45lb, [lb(45), lb(25)], collar: 5)
        // The approved plate-loading mockup: 138.7 lb on a 45 lb bar.
        let mockup = load(.bar45lb, [kg(20), kg(1.25)])
        func item(_ name: String, _ loadout: Loadout, _ theme: PlateThemeID, _ shot: StudioShot,
                  style: PlateVisualStyle = .steel) -> Item {
            let (w, h): (Int, Int) = switch shot {
            case .row: (390, 84)
            case .hero: (390, 219)
            case .blowup: (390, 300)
            }
            return Item(name: name, request: .init(loadout: loadout, style: style, theme: theme, shot: shot,
                                                   width: w, height: h, scale: 3))
        }
        return [
            item("01-row-squat\(Weight.trim(squat115.totalLb))-custom", squat115, .custom, .row),
            item("02-row-press\(Weight.trim(press100.totalLb))-custom", press100, .custom, .row),
            item("03-hero-\(Weight.trim(lb225.totalLb))-lbColourBumpers", lb225, .lbColourBumpers, .hero),
            item("04-hero-squat\(Weight.trim(squat115.totalLb))-custom", squat115, .custom, .hero),
            item("05-hero-mixed-lbBlackIron", mixed, .lbBlackIron, .hero),
            item("06-hero-kg-iwfCompetition", kgs, .iwfCompetition, .hero, style: .bumper),
            item("07-hero-\(Weight.trim(lb315.totalLb))-ipfCalibrated", lb315, .ipfCalibrated, .hero),
            item("08-blowup-mixed-lbColourBumpers", mixed, .lbColourBumpers, .blowup),
            item("09-blowup-kg-iwfCompetition", kgs, .iwfCompetition, .blowup, style: .bumper),
            item("10-hero-collars-cadenceHouse", collared, .cadenceHouse, .hero),
            item("11-row-mixed-lbGreyHammertone", mixed, .lbGreyHammertone, .row),
            item("12-hero-mixed-blackBumpersBand", mixed, .blackBumpersBand, .hero),
            item("13-hero-mockup-custom", mockup, .custom, .hero, style: .bumper),
            item("14-blowup-mockup-custom", mockup, .custom, .blowup, style: .bumper),
            item("15-hero-kg-iwfTraining", kgs, .iwfTraining, .hero, style: .bumper),
            item("16-hero-machined-steel", mixed, .lbMachinedSteel, .hero),
            item("17-blowup-calibrated-gloss", kgs, .ipfCalibratedGloss, .blowup),
            item("18-hero-empty-bar", load(.bar20kg, []), .custom, .hero),
            item("19-blowup-fractional", load(.bar20kg, [kg(5), kg(0.625)]), .custom, .blowup),
            item("20-hero-long-stack", framingLoadout, .lbColourBumpers, .hero),
            item("21-hero-135-lbColourBumpers", load(.bar45lb, [lb(45)]), .lbColourBumpers, .hero),
            item("22-hero-136-lightweight-collars", load(.bar45lb, [lb(45)], collar: 1), .lbColourBumpers, .hero),
            item("23-blowup-collared-mixed", collaredMixed, .custom, .blowup, style: .bumper),
            item("24-blowup-collared-steel", collaredMixed, .custom, .blowup, style: .steel),
        ]
    }
}

extension RenderLab {
    static func checkCollarClearance() -> [String] {
        var failures: [String] = []
        let single = Loadout(bar: .bar45lb, perSide: [PlateCount(plate: Plate(value: 45, unit: .lb), count: 1)], collarLb: 1)
        for load in [single, collaredMixed] {
            for width: CGFloat in [343, 390, 398, 780] {
                let size = CGSize(width: width, height: width == 780 ? 600 : 300)
                let scene = PhotographicBar(loadout: load, style: .bumper, theme: .custom,
                                            size: size, shot: .blowup, progress: 1, captionSize: width == 780 ? 28 : 14)
                let plates = scene.projectedPlates
                guard let clamp = scene.inspectionCollar(plates), let outer = plates.last(where: { $0.disc.side < 0 }),
                      CGRect(origin: .zero, size: size).contains(clamp.frame),
                      clamp.frame.width >= 16, outer.bounds.minX - clamp.frame.maxX >= 10 else {
                    failures.append("\(width) pt, \(load.perSideLabel): collar missing, clipped or touching the outer plate")
                    continue
                }
            }
        }
        return failures
    }

    /// A flat face can still produce a valid PNG. Probe the exposed middle
    /// of the actual photographed tread on both the near and far plate.
    static func checkReferencePlate() -> [String] {
        let plate = Plate(value: 45, unit: .lb)
        let loadout = Loadout(bar: .bar45lb, perSide: [PlateCount(plate: plate, count: 1)], collarLb: 0)
        let scene = PhotographicBar(loadout: loadout, style: .bumper, theme: .lbColourBumpers,
                                    size: CGSize(width: 1672, height: 941), shot: .hero, progress: 0)
        var failures: [String] = []
        for item in scene.projectedPlates {
            let expected = item.disc.side < 0 ? CGPoint(x: 357, y: 446) : CGPoint(x: 1351, y: 332)
            if hypot(item.centre.x - expected.x, item.centre.y - expected.y) > 1 {
                failures.append("135 lb reference hub out of registration at \(item.centre)")
            }
            guard let cg = PhotoEquipment.disc(plate: plate, theme: .lbColourBumpers, style: .bumper, aspect: item.aspect)?.cgImage
            else { failures.append("135 lb product missing"); continue }
            let depth = PhotoEquipment.axialScale * item.disc.thickness / (2 * item.disc.radius)
            let bounds = PhotoEquipment.bounds(depth: depth, aspect: item.aspect)
            let x = Int(((item.aspect / 2 + depth / 2 - bounds.minX) * 512).rounded())
            let y = Int(((-PhotoEquipment.axisRise * depth / 2 - bounds.minY) * 512).rounded())
            guard let sample = cg.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else {
                failures.append("135 lb tread lies outside its product art"); continue
            }
            var rgba = [UInt8](repeating: 0, count: 4)
            rgba.withUnsafeMutableBytes { bytes in
                let bitmap = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                let context = CGContext(data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmap)
                context?.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            }
            if rgba[3] < 245 || rgba[2] <= rgba[0] {
                failures.append("135 lb tread missing its photographed blue rubber at \(x),\(y)")
            }
        }
        return failures
    }

    /// Inspect the same projected rectangles that the compositor draws.
    static func checkFraming() async -> [String] {
        var failures: [String] = []
        let cases: [(CGFloat, CGFloat, CGFloat)] = [(592, 300, 1), (1184, 300, 2), (1184, 600, 2)]
        for (width, height, scale) in cases {
            let captionSize = 14 * scale
            let captionHeight = UIFont.monospacedDigitSystemFont(ofSize: captionSize, weight: .semibold).lineHeight + 12
            let scene = PhotographicBar(loadout: framingLoadout, style: .bumper, theme: .lbColourBumpers,
                                        size: CGSize(width: width, height: height), shot: .blowup,
                                        progress: 1, captionSize: captionSize)
            let viewport = CGRect(x: 0, y: 0, width: width, height: height - captionHeight)
            for item in scene.projectedPlates where item.disc.side < 0 && !viewport.contains(item.bounds) {
                failures.append("\(Int(width))x\(Int(height)): plate \(item.disc.index + 1) clips at \(item.bounds)")
            }
        }
        return failures
    }

}

struct RenderLabView: View {
    @State private var rendered: [(name: String, image: UIImage)] = []
    @State private var done = false
    @State private var failed: [String] = []

    var body: some View {
#if DEBUG
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if RenderLab.framingOnly {
                    BarbellInspectionView(solution: PlateSolution(loadout: RenderLab.framingLoadout,
                                                                  targetLb: RenderLab.framingLoadout.totalLb),
                                          plateStyle: .bumper, plateTheme: .lbColourBumpers)
                        .preferredColorScheme(.dark)
                }
                ForEach(rendered, id: \.name) { entry in
                    Text(entry.name).font(.caption.monospaced())
                    Image(uiImage: entry.image).resizable().scaledToFit()
                }
                if done {
                    // The UI test reads this label: a render that failed must fail the run.
                    Text(failed.isEmpty ? "render-lab-done" : "render-lab-failed: \(failed.joined(separator: ", "))")
                        .font(.caption).accessibilityIdentifier("render-lab-done")
                }
            }
            .padding()
        }
        .background(Color.black)
        .task { await run() }
#else
        EmptyView()
#endif
    }

    private func export(_ image: UIImage, named name: String, in directory: URL) {
        guard let bytes = image.pngData() else {
            failed.append("PNG encoding failed for \(name)")
            return
        }
        do {
            try bytes.write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
            rendered.append((name, image))
        } catch {
            failed.append("\(name): \(error.localizedDescription)")
        }
    }

    private func run() async {
        if RenderLab.framingOnly {
            failed = await RenderLab.checkFraming()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("studio-framing-proof.txt")
            try? (failed.isEmpty ? "PASS" : failed.joined(separator: "\n")).write(to: url, atomically: true, encoding: .utf8)
            done = true
            return
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("render-lab", isDirectory: true)
        do {
            if FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.removeItem(at: dir)
            }
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            failed.append("Render directory: \(error.localizedDescription)")
            done = true
            return
        }
        // Stored renders would let the lab show an earlier build's output.
        await StudioRenderer.shared.purge()
        var timings = ""
        // An asset-catalog omission would otherwise take the renderer's
        // recovery path and still yield a perfectly valid PNG.
        for name in PhotoEquipment.stageNames + PhotoEquipment.componentNames {
            if UIImage(named: name)?.cgImage == nil { failed.append("missing " + name) }
        }
        failed.append(contentsOf: RenderLab.checkReferencePlate())
        failed.append(contentsOf: RenderLab.checkCollarClearance())
        if let diag = UIImage(named: PhotoEquipment.stage(.custom)) {
            timings += "environment \(Int(diag.size.width))x\(Int(diag.size.height))\n"
            export(diag, named: "00-diag-environment", in: dir)
        } else {
            failed.append("Missing environment image")
        }
        for item in RenderLab.matrix {
            let start = Date()
            guard let image = await StudioRenderer.shared.render(item.request) else {
                timings += "\(item.name) FAILED\n"
                failed.append(item.name)
                continue
            }
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            export(image, named: item.name, in: dir)
            timings += "\(item.name) \(ms) ms\n"
        }
        for failure in failed { timings += "FAILED " + failure + "\n" }
        do {
            try timings.write(to: dir.appendingPathComponent("timings.txt"), atomically: true, encoding: .utf8)
        } catch {
            failed.append("Render timings: \(error.localizedDescription)")
        }
        done = true
    }
}
