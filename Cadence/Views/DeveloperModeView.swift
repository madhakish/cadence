#if DEBUG || CADENCE_DIAGNOSTICS
import Accessibility
import CadenceCore
import SwiftUI

/// Isolate trace observation here so events never invalidate the tab tree.
/// SwiftUI cancels the sleep on scene deactivation or when recording stops.
struct DiagnosticSampler: View {
    @Environment(\.scenePhase) private var phase
    private let recorder = DeveloperRecorder.shared

    var body: some View {
        let active = phase == .active && recorder.trace.isRecording
        Color.clear.task(id: active) { @MainActor in
            guard active else { return }
            let clock = ContinuousClock()
            while !Task.isCancelled {
                let due = clock.now + .milliseconds(500)
                do { try await clock.sleep(until: due, tolerance: .milliseconds(20)) }
                catch { return }
                guard !Task.isCancelled, phase == .active, recorder.trace.isRecording else { return }
                let now = clock.now
                if DiagnosticTrace.lateCheck(due: due, at: now) {
                    recorder.trace.record(.lateCheck, since: due, at: now)
                }
            }
        }
    }
}

struct MarkIssueButton: View {
    private let recorder = DeveloperRecorder.shared
    @State private var marks = 0

    var body: some View {
        if recorder.trace.isRecording {
            Button {
                recorder.trace.record(.issue)
                marks += 1
                AccessibilityNotification.Announcement("Issue marked").post()
            } label: {
                Label("Mark issue", systemImage: "flag.fill")
            }
            .accessibilityIdentifier("diagnostics-mark")
            .sensoryFeedback(.success, trigger: marks)
        }
    }
}

struct DeveloperModeView: View {
    private let recorder = DeveloperRecorder.shared
    @State private var confirmClear = false
    @State private var reviewOnly = false

    var body: some View {
        let trace = recorder.trace
        let events = trace.events
        let flagged = events.filter { $0.kind.needsReview }
        List {
            Section {
                if trace.isRecording {
                    Label("Recording on this iPhone", systemImage: "record.circle")
                        .foregroundStyle(Theme.good)
                    MarkIssueButton()
                    Button("Stop recording") { recorder.trace.stop() }
                        .accessibilityIdentifier("diagnostics-stop")
                } else if events.isEmpty {
                    Button {
                        recorder.trace.start()
                    } label: {
                        Label("Start recording", systemImage: "record.circle")
                    }
                    .accessibilityIdentifier("diagnostics-start")
                } else {
                    NavigationLink {
                        DiagnosticReportView(trace: trace)
                    } label: {
                        Label("Review report", systemImage: "doc.text.magnifyingglass")
                    }
                    .accessibilityIdentifier("diagnostics-review")
                    Button("Clear recording", role: .destructive) { confirmClear = true }
                }
            } footer: {
                Text("Keeps actions, timings, Watch sync and Health export outcomes in memory. No workout values or health readings. Nothing is sent automatically. Quitting Cadence clears the trace.")
            }

            if !events.isEmpty {
                Section {
                    Toggle("Marked issues and warnings (\(flagged.count))", isOn: $reviewOnly)
                    if trace.omitted > 0 {
                        Text("\(trace.omitted) older events omitted. The last marker keeps its preceding 12 events.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    ForEach((reviewOnly ? flagged : events).reversed()) { event in
                        VStack(alignment: .leading, spacing: 5) {
                            if event.kind.needsReview {
                                Label(event.kind.rawValue, systemImage: event.kind == .issue ? "flag.fill" : "exclamationmark.triangle")
                                    .foregroundStyle(Theme.warn)
                            } else {
                                Text(event.kind.rawValue)
                            }
                            Text("#\(event.id)  +\(event.elapsedMS) ms" + (event.durationMS.map { "  ·  took \($0) ms" } ?? ""))
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    Text("Timeline · newest first")
                }
            }
        }
        .themeListBackground()
        .plateCalculatorClearance()
        .navigationTitle("Developer Mode")
        .confirmationDialog("Delete this diagnostic recording?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Delete recording", role: .destructive) {
                recorder.trace.clear()
                reviewOnly = false
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

private struct DiagnosticReportView: View {
    let trace: DiagnosticTrace

    private var report: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "Cadence \(version) (\(build))\n" + trace.report
    }

    var body: some View {
        List {
            Section {
                ShareLink(item: report) {
                    Label("Share report", systemImage: "square.and.arrow.up")
                }
            } footer: {
                Text("Review the timeline before sharing. Actions and timing can reveal training patterns.")
            }
            Text(verbatim: report)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
                .accessibilityIdentifier("diagnostics-report")
        }
        .themeListBackground()
        .plateCalculatorClearance()
        .navigationTitle("Diagnostic report")
        .navigationBarTitleDisplayMode(.inline)
    }
}
#endif
