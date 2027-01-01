#if DEBUG || CADENCE_DIAGNOSTICS
import CadenceCore
import Foundation
import Observation

/// Process-local only. Keep timers and instrumentation out of the model store.
@MainActor @Observable
final class DeveloperRecorder {
    static let shared = DeveloperRecorder()
    var trace = DiagnosticTrace()

    func record(_ kind: DiagnosticTrace.Kind, since start: ContinuousClock.Instant? = nil) {
        guard trace.isRecording else { return }
        trace.record(kind, since: start)
    }

    /// Observe the existing export task once. The start instant keeps a late
    /// result out of a subsequent recording. Never issue another Health write.
    func didBank(_ summary: SessionSummary, since start: ContinuousClock.Instant) {
        guard trace.isRecording else { return }
        trace.record(.banked, since: start)
        guard let export = summary.healthExport else {
            if summary.healthExportNotice != nil { trace.record(.healthSkipped) }
            return
        }
        let requested = ContinuousClock.now
        trace.record(.healthStarted, at: requested)
        Task {
            let outcome: DiagnosticTrace.Kind
            switch await export.value {
            case .saved: outcome = .healthSaved
            case .unavailable: outcome = .healthUnavailable
            case .notAuthorized: outcome = .healthPermission
            case .failed: outcome = .healthUnconfirmed
            }
            trace.record(outcome, since: requested)
        }
    }
}
#endif
