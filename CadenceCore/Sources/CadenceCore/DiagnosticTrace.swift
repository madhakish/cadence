import Foundation

/// A phone-side trace. Only fixed event names and relative timings cross this
/// boundary. No free text, model IDs, wall clock, error payloads or samples.
public struct DiagnosticTrace {
    public enum Kind: String, Sendable {
        case issue = "Issue marked"
        case lateCheck = "Main actor check ran late"
        case tab = "Tab tapped"
        case start = "Workout clock started"
        case setChanged = "Set status changed"
        case setFailed = "Set update failed"
        case banked = "Session saved locally"
        case bankFailed = "Session save failed"
        case platesOpened = "Calculator opened"
        case target = "Target mode selected"
        case reverse = "On the bar selected"
        case countChanged = "Plate count edited"
        case reordered = "Plate order edited"
        case inspected = "Bar inspector opened"
        case watchWaiting = "Watch changes waiting for session start"
        case watchSaved = "Watch changes saved locally"
        case watchSaveFailed = "Watch changes could not be saved"
        case watchFailed = "Watch processing failed"
        case watchRest = "Watch rest update received"
        case healthStarted = "Health export requested"
        case healthSaved = "Health export confirmed"
        case healthUnavailable = "Health unavailable"
        case healthPermission = "Health write permission needed"
        case healthUnconfirmed = "Health export unconfirmed"
        case healthSkipped = "Health export skipped with a notice"

        public var needsReview: Bool {
            switch self {
            case .issue, .lateCheck, .setFailed, .bankFailed, .watchSaveFailed, .watchFailed,
                 .healthUnavailable, .healthPermission, .healthUnconfirmed, .healthSkipped:
                return true
            default: return false
            }
        }
    }

    public struct Event: Identifiable, Sendable {
        public let id: Int
        public let kind: Kind
        public let elapsedMS: Int
        public let durationMS: Int?

        public var line: String {
            let timing = durationMS.map { " (\($0) ms)" } ?? ""
            return "#\(id) +\(elapsedMS) ms  \(kind.rawValue)\(timing)"
        }
    }

    public static let capacity = 200
    private var origin: ContinuousClock.Instant?
    private var recent: [Event] = []
    private var pinned: [Event] = []
    private var count = 0

    public init() {}

    public var isRecording: Bool { origin != nil }

    /// Keep the last marker and its preceding twelve events even if the
    /// workout outlasts the rolling buffer. IDs expose any gap in the trace.
    public var events: [Event] {
        guard let first = recent.first else { return [] }
        return pinned.prefix { $0.id < first.id } + recent
    }

    public var omitted: Int { count - events.count }

    public mutating func start(at now: ContinuousClock.Instant = .now) {
        guard count == 0, !isRecording else { return }
        origin = now
    }

    public mutating func stop() { origin = nil }

    public mutating func clear() { self = Self() }

    public mutating func record(_ kind: Kind, since start: ContinuousClock.Instant? = nil,
                                at now: ContinuousClock.Instant = .now) {
        guard let origin, (start ?? now) >= origin, now >= (start ?? now) else { return }
        count += 1
        if recent.count == Self.capacity { recent.removeFirst() }
        recent.append(Event(id: count, kind: kind, elapsedMS: milliseconds(now - origin),
                            durationMS: start.map { milliseconds(now - $0) }))
        if kind == .issue { pinned = Array(recent.suffix(13)) }
    }

    /// Report only the time beyond the deadline. Scheduling delay is evidence
    /// to investigate, not proof that a particular view blocked the UI.
    public static func lateCheck(due: ContinuousClock.Instant, at now: ContinuousClock.Instant) -> Bool {
        now - due >= .milliseconds(250)
    }

    public var report: String {
        let rows = events
        let review = rows.filter { $0.kind.needsReview }.count
        var lines = ["Cadence • iPhone diagnostics",
                     "\(rows.count) events shown · \(omitted) omitted · \(review) marked or needing review"]
        if let slowest = rows.filter({ $0.durationMS != nil }).max(by: { ($0.durationMS ?? 0) < ($1.durationMS ?? 0) }) {
            lines.append("Longest measured interval: \(slowest.line)")
        }
        lines.append("Elapsed from start · operation duration in parentheses")
        return (lines + rows.map(\.line)).joined(separator: "\n")
    }

    private func milliseconds(_ duration: Duration) -> Int {
        let parts = duration.components
        return Int(parts.seconds * 1_000 + parts.attoseconds / 1_000_000_000_000_000)
    }
}
