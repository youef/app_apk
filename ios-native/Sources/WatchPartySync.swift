import Foundation

enum WatchPartyControlPolicy {
    static func allows(
        mode: String,
        isHost: Bool,
        isModerator: Bool,
        isMember: Bool
    ) -> Bool {
        if isHost { return true }
        switch mode {
        case "host_and_moderators":
            return isModerator
        case "all_members":
            return isMember
        default:
            return false
        }
    }
}

struct WatchPartySyncDecision: Equatable {
    let shouldSeek: Bool
    let targetSeconds: Double

    static func evaluate(
        currentSeconds: Double,
        targetSeconds: Double,
        tolerance: Double = 1.0
    ) -> WatchPartySyncDecision {
        let safeTarget = targetSeconds.isFinite ? max(0, targetSeconds) : 0
        let safeTolerance = tolerance.isFinite ? max(0, tolerance) : 1.0
        guard currentSeconds.isFinite else {
            return WatchPartySyncDecision(shouldSeek: true, targetSeconds: safeTarget)
        }
        let drift = abs(currentSeconds - safeTarget)
        return WatchPartySyncDecision(shouldSeek: drift > safeTolerance, targetSeconds: safeTarget)
    }
}

enum WatchPartySyncRetry {
    static func delaySeconds(consecutiveFailures: Int) -> UInt64 {
        guard consecutiveFailures > 0 else { return 1 }
        let exponent = min(consecutiveFailures - 1, 3)
        return min(8, UInt64(1) << exponent)
    }
}
