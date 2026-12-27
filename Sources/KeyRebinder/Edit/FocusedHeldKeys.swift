import Foundation

/// Synthetic contract only. A route identifies the destination of this event, not the focused
/// window. Delivery must be conditional on that route still holding at the recipient.
protocol FocusedKeyDelivery: AnyObject {
    func route(for attempt: FocusedHeldKeys.Attempt) -> FocusedHeldKeys.Evidence?
    /// Return a receipt from the recipient, not an echo of the route or a queue acknowledgement.
    func deliver(_ route: FocusedHeldKeys.Evidence) -> FocusedHeldKeys.Evidence?
}

/// A single, serialized stream. Neither focus nor the current layout participates after down.
struct FocusedHeldKeys: ~Copyable {
    struct Input: Equatable {
        let connection: UUID // Fresh for each attachment, not a vendor/product ID.
        let press: FocusedLayoutGate.Press // Original down, including for repeats and up.

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.connection == rhs.connection && lhs.press === rhs.press
        }

        func conflicts(with other: Input) -> Bool {
            press === other.press || (connection == other.connection && press.key == other.press.key)
        }
    }

    enum Edge { case down, repeatKey, up }
    enum Follow { case repeatKey, up, cancel }
    enum Result {
        case delivered, duplicateDown, collision, unpaired, unroutable, uncertain
        case releasePending, cancelled, lateUp
    }

    final class Attempt {
        let input: Input
        let output: KarabinerEvent
        let edge: Edge

        init(_ input: Input, output: KarabinerEvent, edge: Edge) {
            self.input = input
            self.output = output
            self.edge = edge
        }
    }

    struct Evidence {
        let attempt: Attempt
        let recipient: FocusedWindowSession
    }

    private struct Hold {
        enum State { case active, cancelling, physicallyUp, awaitingLateUp }
        let down: Evidence
        var state = State.active
    }

    private var holds: [Hold] = []
    private var session: (any FocusedKeyDelivery)?
    private(set) var blocked: Bool
    var outstanding: [Evidence] { holds.compactMap { $0.state == .awaitingLateUp ? nil : $0.down } }

    /// A clean start is an external assumption in fixtures. An empty table after a crash
    /// tells us nothing about what is still down at the recipient.
    enum Start { case unknown, knownClear }

    init(start: Start = .unknown) {
        blocked = start == .unknown
    }

    /// Loss is terminal for this stream, even if the same backend object later reports ready.
    mutating func backendLost() {
        blocked = true
    }

    private mutating func canUse(_ backend: any FocusedKeyDelivery) -> Bool {
        if let session, session !== backend { backendLost() }
        return !blocked
    }

    // Unlike a failed route check, an unacknowledged send may already have taken effect.
    // Keep the obligation and stop rather than risk delivering a second release.
    private mutating func send(_ route: Evidence, via backend: any FocusedKeyDelivery) -> Result {
        guard let receipt = backend.deliver(route), receipt.attempt === route.attempt,
              receipt.recipient == route.recipient else {
            blocked = true
            return .uncertain
        }
        return .delivered
    }

    mutating func down(_ input: Input, binding: FocusedLayoutBinding, confirmation: FocusedLayoutGate.Confirmation?,
                       availability: FocusedLayoutBinding.Availability, now: ContinuousClock.Instant,
                       via backend: any FocusedKeyDelivery) -> Result {
        if availability == .backendUnavailable || availability == .authorizationLost { backendLost() }
        guard canUse(backend) else { return .uncertain }
        guard !holds.contains(where: { input.conflicts(with: $0.down.attempt.input) }) else { return .duplicateDown }
        let replacement = binding.replacement(forNewDown: input.press, confirmation: confirmation, availability: availability, now: now)
        let attempt = Attempt(input, output: replacement ?? input.press.key, edge: .down)
        // Do not assume different devices or windows have independent output state.
        guard !outstanding.contains(where: { $0.attempt.output == attempt.output }) else { return .collision }
        guard let route = backend.route(for: attempt), route.attempt === attempt,
              route.recipient.processID == input.press.targetPID,
              replacement == nil || confirmation?.focusedWindowMatches == [route.recipient] else { return .unroutable }
        session = backend
        holds.append(Hold(down: route))
        return send(route, via: backend)
    }

    mutating func follow(_ event: Follow, for input: Input, via backend: any FocusedKeyDelivery) -> Result {
        guard canUse(backend) else { return .uncertain }
        guard let index = holds.firstIndex(where: { $0.down.attempt.input == input }) else { return .unpaired }
        let hold = holds[index]
        if hold.state == .awaitingLateUp {
            guard event == .up else { return .cancelled }
            holds.remove(at: index)
            return .lateUp
        }

        // A failed route can be tried again, but never resume repeats after release starts.
        switch event {
        case .repeatKey:
            guard hold.state == .active else { return .releasePending }
        case .up:
            holds[index].state = .physicallyUp
        case .cancel:
            if hold.state == .active { holds[index].state = .cancelling }
        }
        let down = hold.down
        let attempt = Attempt(input, output: down.attempt.output, edge: event == .repeatKey ? .repeatKey : .up)
        guard let route = backend.route(for: attempt), route.attempt === attempt,
              route.recipient == down.recipient else { return .unroutable }
        guard send(route, via: backend) == .delivered else { return .uncertain }
        if holds[index].state == .physicallyUp { holds.remove(at: index) }
        else if event == .cancel { holds[index].state = .awaitingLateUp }
        return .delivered
    }
}
