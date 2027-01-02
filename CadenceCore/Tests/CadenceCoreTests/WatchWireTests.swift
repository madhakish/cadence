import XCTest
@testable import CadenceCore

final class WatchWireTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private var settings: WatchSettings {
        WatchSettings(accessoryRestSeconds: 90, secondaryRestSeconds: 180, mainUpperRestSeconds: 180,
                      mainCompoundRestSeconds: 300, autoStartRest: true, haptics: true, unit: "lb",
                      healthKitEnabled: false)
    }

    func testEveryMessageRoundTripsThroughAPropertyListDictionary() throws {
        let snapshot = SyncSessionSnapshot(title: "Day A", position: nil, builtAt: t0, exercises: [],
                                           phoneContext: Data([1, 2, 3]))
        let op = SyncOperation(id: "op-1", sessionID: "s", device: .watch, seq: 1, version: 1, timestamp: t0,
                               payload: .sessionStarted(snapshot))
        let messages: [WatchWire] = [
            .operations([op]),
            .ack(SyncAck(sessionID: "s", device: .watch, throughSeq: 4)),
            .plan(WatchPlan(next: snapshot, settings: settings, sentAt: t0)),
            .requestPlan,
            .join(sessionID: "s"),
            .requestJoin(sessionID: "s", requestID: "tap"),
            .joinReply(requestID: "tap", result: .start([op])),
            .joinReply(requestID: "expired", result: .unavailable),
            .recordingStored(recordingID: "r"),
        ]
        for message in messages {
            let dictionary = try message.dictionary()
            XCTAssertTrue(PropertyListSerialization.propertyList(dictionary, isValidFor: .binary),
                          "WatchConnectivity only carries property-list values")
            XCTAssertEqual(WatchWire.decode(dictionary), message)
        }
        XCTAssertNil(WatchWire.decode(["something": "else"]))
    }

    // [INV-WATCH-SYNC-CONVERGES] Continue must work before and after the
    // phone discards acknowledged operations. Reusing a new seq 1 would
    // silently lose the next edit in the other device's replica.
    func testContinueReplaysStartThenRecoversTheAcknowledgedReplica() throws {
        let exercise = SyncPlannedExercise(
            id: "row", catalog: SyncCatalogExercise(exerciseID: "one", name: "Fixture"),
            sets: [SyncPlannedSet(id: "a", reps: 4, weightLb: 10),
                   SyncPlannedSet(id: "b", reps: 6, weightLb: 15)])
        let snapshot = SyncSessionSnapshot(title: "Fixture", position: nil, builtAt: t0, exercises: [exercise])
        var phone = SyncEndpoint(device: .phone)
        let start = try XCTUnwrap(phone.start(sessionID: "s", snapshot: snapshot, operationID: "start", now: t0))
        XCTAssertEqual(phone.joinResult(sessionID: "s", startedAt: t0), .start([start]))
        XCTAssertEqual(phone.joinResult(sessionID: "old", startedAt: t0), .unavailable)

        phone.acknowledge(SyncAck(sessionID: "s", device: .phone, throughSeq: 1))
        XCTAssertTrue(phone.outbox.isEmpty)
        guard case .resume = phone.joinResult(sessionID: "s", startedAt: t0) else {
            return XCTFail("An empty outbox needs a usable reply")
        }
        let edit = try XCTUnwrap(phone.issue(.setPerformed(setID: "a", patch: SyncSetPatch(status: .completed)),
                                             operationID: "done", now: t0))
        let response = WatchWire.joinReply(requestID: "retry", result: phone.joinResult(sessionID: "s", startedAt: t0))
        let decoded = try XCTUnwrap(WatchWire.decode(try response.dictionary()))
        guard case .joinReply("retry", .resume(var watch, let startedAt)) = decoded else {
            return XCTFail("An edit-only outbox cannot bootstrap the watch")
        }
        XCTAssertEqual(startedAt, t0)
        XCTAssertEqual(watch.device, .watch)
        XCTAssertTrue(watch.outbox.isEmpty)
        XCTAssertEqual(watch.replica?.sets["a"]?.status.value, .completed)
        XCTAssertEqual(watch.receive(edit), .duplicate)
        let next = try XCTUnwrap(watch.issue(.setPerformed(setID: "b", patch: SyncSetPatch(status: .completed)),
                                            operationID: "watch-done", now: t0))
        XCTAssertGreaterThan(next.version, edit.version)
        XCTAssertEqual(phone.receive(next), .applied)
        XCTAssertEqual(phone.replica?.view(), watch.replica?.view())
        XCTAssertEqual(phone.joinResult(sessionID: "s", startedAt: t0), .unavailable,
                       "Do not issue a competing Watch sequence")
    }

    func testContinueRejectsIncompleteEndedAndWatchStartedSessions() throws {
        let snapshot = SyncSessionSnapshot(title: "Fixture", position: nil, builtAt: t0, exercises: [])
        let unavailable = WatchJoinResult.unavailable
        var phone = SyncEndpoint(device: .phone)
        XCTAssertEqual(phone.joinResult(sessionID: "s", startedAt: t0), unavailable)
        var watch = SyncEndpoint(device: .watch)
        let watchStart = try XCTUnwrap(watch.start(sessionID: "s", snapshot: snapshot, operationID: "w", now: t0))
        var other = phone
        other.receive(watchStart)
        XCTAssertEqual(other.joinResult(sessionID: "s", startedAt: t0), unavailable)

        _ = try XCTUnwrap(phone.start(sessionID: "s", snapshot: snapshot, operationID: "p", now: t0))
        var lostAck = phone
        var peer = SyncEndpoint(device: .watch)
        peer.receive(try XCTUnwrap(phone.outbox.first))
        let edit = try XCTUnwrap(peer.issue(.restChanged(nil), operationID: "edit", now: t0))
        XCTAssertEqual(lostAck.receive(edit), .applied)
        XCTAssertEqual(lostAck.joinResult(sessionID: "s", startedAt: t0), unavailable,
                       "The phone still has its start but cannot reuse Watch sequence 1")
        var gapped = phone
        let future = SyncOperation(id: "late", sessionID: "s", device: .watch, seq: 2, version: 3,
                                   timestamp: t0, payload: .restChanged(nil))
        XCTAssertEqual(gapped.receive(future), .buffered)
        XCTAssertEqual(gapped.joinResult(sessionID: "s", startedAt: t0), unavailable)
        let end = SyncSessionEnd(endedAt: t0, operationIDs: [], health: .notWritten)
        _ = try XCTUnwrap(phone.issue(.sessionEnded(end), operationID: "end", now: t0))
        XCTAssertEqual(phone.joinResult(sessionID: "s", startedAt: t0), unavailable)
    }

    func testAPlanBuiltOnAnEarlierDayIsStale() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let plan = WatchPlan(next: SyncSessionSnapshot(title: "Day A", position: nil, builtAt: t0, exercises: []),
                             settings: settings, sentAt: t0)
        XCTAssertFalse(plan.isStale(now: t0.addingTimeInterval(3600), calendar: calendar))
        XCTAssertTrue(plan.isStale(now: t0.addingTimeInterval(86_400 * 2), calendar: calendar))
        XCTAssertFalse(WatchPlan(next: nil, settings: settings, sentAt: t0).isStale(now: t0.addingTimeInterval(86_400 * 9)))
    }

    func testRestFollowsTheEntryRole() {
        XCTAssertEqual(settings.restSeconds(forRole: "main"), 300)
        XCTAssertEqual(settings.restSeconds(forRole: "secondary"), 180)
        XCTAssertEqual(settings.restSeconds(forRole: nil), 90)
    }
}
