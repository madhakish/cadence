import XCTest
import CadenceCore

final class DiagnosticTraceTests: XCTestCase {
    private let zero = ContinuousClock.now

    func testDefaultOffAndStoppedReportIsFrozenUntilCleared() {
        var trace = DiagnosticTrace()
        trace.record(.tab)
        XCTAssertTrue(trace.events.isEmpty)
        trace.start(at: zero)
        trace.record(.banked, at: zero + .seconds(1))
        trace.stop()
        let frozen = trace.report
        trace.start()
        trace.record(.issue)
        XCTAssertFalse(trace.isRecording)
        XCTAssertEqual(trace.report, frozen)
        trace.clear()
        XCTAssertTrue(trace.events.isEmpty)
        XCTAssertFalse(trace.isRecording)
        XCTAssertEqual(trace.omitted, 0)
    }

    func testLateOrOutOfOrderResultsCannotContaminateNextCapture() {
        var trace = DiagnosticTrace()
        trace.start(at: zero)
        trace.record(.healthStarted, at: zero)
        trace.clear()
        trace.start(at: zero + .seconds(1))
        trace.record(.healthSaved, since: zero, at: zero + .seconds(2))
        trace.record(.banked, since: zero + .seconds(3), at: zero + .seconds(2))
        XCTAssertTrue(trace.events.isEmpty)
    }

    func testMarkerKeepsPreviousTwelveOnceAndNewMarkerReplacesOldWindow() {
        var trace = DiagnosticTrace()
        trace.start(at: zero)
        for _ in 0..<20 { trace.record(.tab) }
        trace.record(.issue)
        XCTAssertEqual(trace.events.count, 21)
        for _ in 0..<DiagnosticTrace.capacity { trace.record(.countChanged) }
        XCTAssertEqual(trace.events.map(\.id), Array(9...221))
        XCTAssertEqual(trace.omitted, 8)
        trace.record(.issue)
        XCTAssertEqual(trace.events.map(\.id), Array(23...222))
        XCTAssertEqual(trace.omitted, 22)
        trace.clear()
        XCTAssertTrue(trace.events.isEmpty)
        trace.start()
        trace.record(.tab)
        XCTAssertEqual(trace.events.map(\.id), [1])
    }

    func testMainActorLatenessExcludesScheduledSleepAndIgnoresSmallDelays() {
        var trace = DiagnosticTrace()
        trace.start(at: zero)
        let due = zero + .milliseconds(500)
        XCTAssertFalse(DiagnosticTrace.lateCheck(due: due, at: due + .milliseconds(249)))
        let resumed = due + .milliseconds(250)
        XCTAssertTrue(DiagnosticTrace.lateCheck(due: due, at: resumed))
        trace.record(.lateCheck, since: due, at: resumed)
        XCTAssertEqual(trace.events.first?.durationMS, 250)
        XCTAssertEqual(trace.events.first?.elapsedMS, 750)
        XCTAssertEqual(trace.events.first?.kind.needsReview, true)
    }

    func testExactReportSeparatesLocalSaveAndHealthAndUsesOnlyRelativeTimes() {
        var trace = DiagnosticTrace()
        trace.start(at: zero)
        trace.record(.banked, since: zero + .milliseconds(10), at: zero + .milliseconds(25))
        trace.record(.healthStarted, at: zero + .milliseconds(25))
        trace.record(.healthUnconfirmed, since: zero + .milliseconds(25), at: zero + .milliseconds(1100))
        XCTAssertEqual(trace.report, """
        Cadence • iPhone diagnostics
        3 events shown · 0 omitted · 1 marked or needing review
        Longest measured interval: #3 +1100 ms  Health export unconfirmed (1075 ms)
        Elapsed from start · operation duration in parentheses
        #1 +25 ms  Session saved locally (15 ms)
        #2 +25 ms  Health export requested
        #3 +1100 ms  Health export unconfirmed (1075 ms)
        """)
    }
}
