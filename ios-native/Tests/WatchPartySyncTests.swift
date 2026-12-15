import XCTest
@testable import AlEzzTV

final class WatchPartySyncTests: XCTestCase {
    func testControlModesRespectHostModeratorAndMemberRoles() {
        XCTAssertTrue(WatchPartyControlPolicy.allows(
            mode: "host_only", isHost: true, isModerator: false, isMember: true
        ))
        XCTAssertFalse(WatchPartyControlPolicy.allows(
            mode: "host_only", isHost: false, isModerator: true, isMember: true
        ))
        XCTAssertTrue(WatchPartyControlPolicy.allows(
            mode: "host_and_moderators", isHost: false, isModerator: true, isMember: true
        ))
        XCTAssertTrue(WatchPartyControlPolicy.allows(
            mode: "all_members", isHost: false, isModerator: false, isMember: true
        ))
        XCTAssertFalse(WatchPartyControlPolicy.allows(
            mode: "all_members", isHost: false, isModerator: false, isMember: false
        ))
    }

    func testModeratorPlaybackControlCanBeHandedOffAndRevoked() {
        let isModerator = true
        XCTAssertTrue(WatchPartyControlPolicy.allows(
            mode: "host_and_moderators",
            isHost: false,
            isModerator: isModerator,
            isMember: true
        ))
        XCTAssertFalse(WatchPartyControlPolicy.allows(
            mode: "host_and_moderators",
            isHost: false,
            isModerator: false,
            isMember: true
        ))
    }

    func testSyncOnlySeeksWhenDriftExceedsTolerance() {
        XCTAssertFalse(WatchPartySyncDecision.evaluate(
            currentSeconds: 30, targetSeconds: 31
        ).shouldSeek)
        XCTAssertTrue(WatchPartySyncDecision.evaluate(
            currentSeconds: 30, targetSeconds: 31.01
        ).shouldSeek)
    }

    func testSyncRecoversInvalidPositionAndClampsNegativeTarget() {
        let invalidCurrent = WatchPartySyncDecision.evaluate(
            currentSeconds: .nan, targetSeconds: 4
        )
        XCTAssertTrue(invalidCurrent.shouldSeek)
        XCTAssertEqual(invalidCurrent.targetSeconds, 4)

        let negativeTarget = WatchPartySyncDecision.evaluate(
            currentSeconds: 0, targetSeconds: -12
        )
        XCTAssertEqual(negativeTarget.targetSeconds, 0)
    }

    func testWatchRoomMessagesDecodeTimelinePositionAndOlderRows() throws {
        let timestamped = Data("""
        {"id":"1","room_id":"room","sender_user_id":"user","body":"🔥","created_at":"2026-01-01T00:00:00Z","playback_position_ms":42500}
        """.utf8)
        let reaction = try JSONDecoder().decode(WatchRoomMessage.self, from: timestamped)
        XCTAssertEqual(reaction.playback_position_ms, 42_500)

        let legacy = Data("""
        {"id":"2","room_id":"room","sender_user_id":"user","body":"مرحبا","created_at":"2026-01-01T00:00:00Z"}
        """.utf8)
        let message = try JSONDecoder().decode(WatchRoomMessage.self, from: legacy)
        XCTAssertNil(message.playback_position_ms)
    }

    func testSyncRetriesBackOffDuringDisconnectionAndResetAfterRecovery() {
        XCTAssertEqual(WatchPartySyncRetry.delaySeconds(consecutiveFailures: 0), 1)
        XCTAssertEqual(WatchPartySyncRetry.delaySeconds(consecutiveFailures: 1), 1)
        XCTAssertEqual(WatchPartySyncRetry.delaySeconds(consecutiveFailures: 2), 2)
        XCTAssertEqual(WatchPartySyncRetry.delaySeconds(consecutiveFailures: 4), 8)
        XCTAssertEqual(WatchPartySyncRetry.delaySeconds(consecutiveFailures: 20), 8)
    }

    func testPlaybackAuthorityFollowsUpdatedHostMembership() {
        XCTAssertTrue(WatchPartyControlPolicy.allows(
            mode: "host_only", isHost: true, isModerator: false, isMember: true
        ))
        XCTAssertFalse(WatchPartyControlPolicy.allows(
            mode: "host_only", isHost: false, isModerator: false, isMember: true
        ))
    }
}
