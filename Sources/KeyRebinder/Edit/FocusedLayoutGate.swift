import Foundation

/// Ephemeral identity, not a way to discover a game. Enrollment must independently verify the
/// chosen window and process start time. A title, Java bundle or locator selection cannot do that.
struct FocusedWindowSession: Equatable, Sendable {
    let processID: Int32
    let launchDate: Date
    let windowNumber: UInt32

    init?(processID: Int32, launchDate: Date?, windowNumber: UInt32) {
        guard processID > 0, windowNumber != 0, let launchDate,
              launchDate.timeIntervalSince1970 > 0, launchDate < .distantFuture else { return nil }
        self.processID = processID
        self.launchDate = launchDate
        self.windowNumber = windowNumber
    }
}

/// Decision model only. No focus observer, input tap or delivery side effects.
struct FocusedLayoutGate: Sendable {
    let enrolled: FocusedWindowSession

    // Experimental cutoff for rejecting late evidence, not a wait or a measured latency budget.
    private static let deadline: Duration = .milliseconds(5)

    /// Create one per new down. Reference identity distinguishes events with identical timestamps.
    final class Press: Sendable {
        let key: KarabinerEvent
        let targetPID: Int32?
        let receivedAt: ContinuousClock.Instant

        init(key: KarabinerEvent, targetPID: Int32?, receivedAt: ContinuousClock.Instant) {
            self.key = key
            self.targetPID = targetPID
            self.receivedAt = receivedAt
        }
    }

    /// Supply nil on an incomplete read. startedAt dates the oldest observation, not the time
    /// a cached result was retrieved. Focus can still change between observation and delivery.
    struct Confirmation: Sendable {
        let press: Press
        let startedAt: ContinuousClock.Instant
        let frontmostPID: Int32?
        /// All matches for the focused window, not the first window with similar bounds.
        let focusedWindowMatches: [FocusedWindowSession]
    }

    func accepts(_ press: Press, confirmation: Confirmation?, now: ContinuousClock.Instant) -> Bool {
        guard press.targetPID == enrolled.processID, let confirmation, confirmation.press === press,
              press.receivedAt <= confirmation.startedAt, confirmation.startedAt <= now,
              press.receivedAt.duration(to: now) < Self.deadline,
              confirmation.frontmostPID == enrolled.processID else { return false }
        return confirmation.focusedWindowMatches == [enrolled]
    }
}
