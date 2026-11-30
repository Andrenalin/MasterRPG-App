// @copyright André Trettin

import Foundation

/// Keeps the transform send loop quiet while the object eases into a pose received from another
/// participant.
///
/// `apply(remote:)` tweens to the remote pose over a short duration. The send loop samples the
/// entity during that tween, sees a pose that matches neither the remote one nor the last sent
/// one, and used to broadcast it with a newer timestamp: the other participants jittered, and
/// after a release the object jumped part of the way back. Only local input may produce a send.
/// See CODE_AUDIT_31 §3.4.
struct SpaceRemoteEaseGate: Equatable, Sendable {
    /// Slack after the tween for a frame that lands late.
    static let margin: Duration = .milliseconds(50)

    private(set) var easeEndsAt: ContinuousClock.Instant?

    /// Notes a remote pose that starts a tween of `duration` at `now`.
    mutating func noteRemoteEase(at now: ContinuousClock.Instant, duration: Duration) {
        easeEndsAt = now.advanced(by: duration + Self.margin)
    }

    /// Whether the send loop must skip the pose it sampled at `now`. A local gesture always sends.
    func suppressesSend(at now: ContinuousClock.Instant, isManipulating: Bool) -> Bool {
        guard !isManipulating, let easeEndsAt else { return false }
        return now < easeEndsAt
    }
}
