import Foundation
import Testing
@testable import KeyRebinder

struct FocusedHeldKeysTests {
    private typealias Keys = FocusedHeldKeys
    private let game = FocusedWindowSession(processID: 42, launchDate: Date(timeIntervalSince1970: 100), windowNumber: 7)!
    private let now = ContinuousClock.now

    private func input(_ key: String = "a", on connection: UUID = UUID()) -> Keys.Input {
        .init(connection: connection, press: .init(key: .key(key), targetPID: 42, receivedAt: now))
    }

    private func down(_ input: Keys.Input, in keys: inout Keys, via backend: Fake,
                      focused: Bool = true, availability: FocusedLayoutBinding.Availability = .ready) throws -> Keys.Result {
        let root = TestConfig.parse(#"{"profiles":[{"name":"P","selected":true},{"name":"Layout","simple_modifications":[\#(TestConfig.pair("a", "b"))]}]}"#)
        let binding = try #require(FocusedLayoutBinding(in: root, source: "Layout", enrolled: game))
        let focus = FocusedLayoutGate.Confirmation(press: input.press, startedAt: now, frontmostPID: 42, focusedWindowMatches: [game])
        return keys.down(input, binding: binding, confirmation: focused ? focus : nil, availability: availability, now: now, via: backend)
    }

    @Test func twoConnectionsKeepTheMappedAndBypassedOutputsOfTheirOwnDown() throws {
        var keys = Keys(start: .knownClear)
        let backend = Fake(game)
        let first = input(), second = input()
        #expect(try down(first, in: &keys, via: backend) == .delivered)
        #expect(try down(second, in: &keys, via: backend, focused: false) == .delivered)
        #expect(keys.follow(.repeatKey, for: second, via: backend) == .delivered)
        #expect(keys.follow(.repeatKey, for: first, via: backend) == .delivered)
        #expect(keys.follow(.up, for: first, via: backend) == .delivered)
        #expect(keys.follow(.up, for: second, via: backend) == .delivered)
        #expect(keys.follow(.up, for: second, via: backend) == .unpaired)
        #expect(backend.sent.map(\.attempt.output) == [.key("b"), .key("a"), .key("a"), .key("b"), .key("b"), .key("a")])
        #expect(backend.sent.map(\.attempt.edge) == [.down, .down, .repeatKey, .repeatKey, .up, .up])
        #expect(backend.sent.allSatisfy { $0.recipient == game })
        #expect(keys.outstanding.isEmpty)
    }

    @Test func focusCannotSubstituteForAFreshRouteToTheExactRecipient() throws {
        let sibling = FocusedWindowSession(processID: 42, launchDate: game.launchDate, windowNumber: 8)
        let newLaunch = FocusedWindowSession(processID: 42, launchDate: Date(timeIntervalSince1970: 101), windowNumber: 7)
        let otherApp = FocusedWindowSession(processID: 43, launchDate: game.launchDate, windowNumber: 7)
        for wrong in [sibling, newLaunch, otherApp, nil] {
            var keys = Keys(start: .knownClear)
            let backend = Fake(game)
            let a = input()
            backend.recipient = wrong
            #expect(try down(input(), in: &keys, via: backend) == .unroutable)
            backend.recipient = game
            #expect(try down(a, in: &keys, via: backend) == .delivered)
            backend.recipient = wrong
            #expect(keys.follow(.repeatKey, for: a, via: backend) == .unroutable)
            #expect(keys.follow(.up, for: a, via: backend) == .unroutable)
            #expect(keys.outstanding.count == 1)
            #expect(backend.sent.count == 1)
        }
    }

    @Test func evenAnExactRouteCannotBeReusedForAnotherEvent() throws {
        var keys = Keys(start: .knownClear)
        let backend = Fake(game)
        let a = input()
        #expect(try down(a, in: &keys, via: backend) == .delivered)
        backend.stale = backend.sent.first
        #expect(try down(input("c"), in: &keys, via: backend) == .unroutable)
        #expect(keys.follow(.repeatKey, for: a, via: backend) == .unroutable)
        #expect(keys.follow(.up, for: a, via: backend) == .unroutable)
        #expect(backend.sent.count == 1)
        #expect(keys.outstanding.first?.attempt.input.press === a.press)
    }

    @Test func duplicateDownCannotChangeTheOutputOrStealAnotherConnectionsRelease() throws {
        var keys = Keys(start: .knownClear)
        let backend = Fake(game)
        let a = input(), duplicate = input(on: a.connection)
        let wrongDevice = Keys.Input(connection: UUID(), press: a.press)
        #expect(try down(a, in: &keys, via: backend) == .delivered)
        for other in [duplicate, wrongDevice] {
            #expect(try down(other, in: &keys, via: backend, focused: false) == .duplicateDown)
            #expect(keys.follow(.up, for: other, via: backend) == .unpaired)
        }
        let c = input("c", on: a.connection)
        #expect(try down(c, in: &keys, via: backend) == .delivered)
        #expect(keys.follow(.up, for: c, via: backend) == .delivered)
        #expect(keys.follow(.up, for: a, via: backend) == .delivered)
        #expect(backend.sent.map(\.attempt.output) == [.key("b"), .key("c"), .key("c"), .key("b")])
    }

    @Test func physicalAndMappedOutputsCannotShareAnUnsettledKey() throws {
        for mappedFirst in [true, false] {
            var keys = Keys(start: .knownClear)
            let backend = Fake(game)
            let owner = input(mappedFirst ? "a" : "b")
            let other = input(mappedFirst ? "b" : "a")
            #expect(try down(owner, in: &keys, via: backend) == .delivered)
            #expect(try down(other, in: &keys, via: backend) == .collision)
            #expect(keys.follow(.up, for: other, via: backend) == .unpaired)
            #expect(keys.follow(.up, for: owner, via: backend) == .delivered)
            #expect(backend.sent.map(\.attempt.edge) == [.down, .up])
        }
    }

    @Test func cancellationReleasesOnceAndQuarantinesThePhysicalKeyUntilLateUp() throws {
        var keys = Keys(start: .knownClear)
        let backend = Fake(game)
        let a = input(), next = input(on: a.connection)
        #expect(try down(a, in: &keys, via: backend) == .delivered)
        #expect(keys.follow(.cancel, for: a, via: backend) == .delivered)
        #expect(keys.outstanding.isEmpty)
        #expect(keys.follow(.cancel, for: a, via: backend) == .cancelled)
        #expect(keys.follow(.repeatKey, for: a, via: backend) == .cancelled)
        #expect(try down(next, in: &keys, via: backend) == .duplicateDown)
        let reconnected = input()
        #expect(try down(reconnected, in: &keys, via: backend) == .delivered)
        #expect(keys.follow(.up, for: a, via: backend) == .lateUp)
        #expect(keys.follow(.up, for: reconnected, via: backend) == .delivered)
        #expect(try down(next, in: &keys, via: backend) == .delivered)
        #expect(keys.follow(.up, for: a, via: backend) == .unpaired)
        #expect(keys.follow(.up, for: next, via: backend) == .delivered)
        #expect(backend.sent.map(\.attempt.edge) == [.down, .up, .down, .up, .down, .up])
        #expect(backend.sent.allSatisfy { $0.attempt.output == .key("b") })
    }

    @Test func aBlockedReleaseStillOwnsItsOutputButCannotRepeat() throws {
        for event: Keys.Follow in [.cancel, .up] {
            var keys = Keys(start: .knownClear)
            let backend = Fake(game)
            let a = input()
            #expect(try down(a, in: &keys, via: backend) == .delivered)
            backend.recipient = FocusedWindowSession(processID: 42, launchDate: game.launchDate, windowNumber: 8)
            #expect(keys.follow(event, for: a, via: backend) == .unroutable)
            backend.recipient = game
            #expect(keys.follow(.repeatKey, for: a, via: backend) == .releasePending)
            #expect(try down(input("b"), in: &keys, via: backend) == .collision)
            #expect(keys.follow(.cancel, for: a, via: backend) == .delivered)
            #expect(keys.follow(.up, for: a, via: backend) == (event == .cancel ? .lateUp : .unpaired))
            #expect(backend.sent.map(\.attempt.edge) == [.down, .up])
            #expect(backend.sent.allSatisfy { $0.recipient == game })
        }
    }

    @Test func missingStaleOrWrongReceiptsCannotSettleOrJustifyARetry() throws {
        for failure in [Fake.Receipt.missing, .stale, .wrongRecipient] {
            for event: Keys.Follow in [.up, .cancel, .repeatKey] {
                var keys = Keys(start: .knownClear)
                let backend = Fake(game)
                let a = input()
                #expect(try down(a, in: &keys, via: backend) == .delivered)
                backend.receipt = failure
                #expect(keys.follow(event, for: a, via: backend) == .uncertain)
                backend.receipt = .exact
                #expect(keys.follow(.up, for: a, via: backend) != .delivered)
                #expect(try down(input("c"), in: &keys, via: backend) != .delivered)
                #expect(keys.outstanding.map(\.attempt.input) == [a])
                #expect(backend.sent.count == 2)
            }
        }
    }

    @Test func uncertainDownIsAlsoAnOutstandingObligation() throws {
        var keys = Keys(start: .knownClear)
        let backend = Fake(game)
        backend.receipt = .wrongRecipient
        let a = input()
        #expect(try down(a, in: &keys, via: backend) == .uncertain)
        backend.receipt = .exact
        #expect(keys.follow(.repeatKey, for: a, via: backend) != .delivered)
        #expect(keys.follow(.cancel, for: a, via: backend) != .delivered)
        #expect(keys.outstanding.map(\.attempt.output) == [.key("b")])
        #expect(backend.sent.count == 1)
    }

    @Test func losingAccessOrChangingBackendCannotSettleOldKeysOrRearmOnFocus() throws {
        for loss: FocusedLayoutBinding.Availability? in [.backendUnavailable, .authorizationLost, nil] {
            var keys = Keys(start: .knownClear)
            let backend = Fake(game), replacement = Fake(game)
            let a = input()
            #expect(try down(a, in: &keys, via: backend) == .delivered)
            if let loss {
                #expect(try down(input("c"), in: &keys, via: backend, availability: loss) == .uncertain)
            } else {
                #expect(keys.follow(.cancel, for: a, via: replacement) == .uncertain)
            }
            #expect(keys.follow(.up, for: a, via: backend) == .uncertain)
            #expect(try down(input("d"), in: &keys, via: backend) == .uncertain)
            #expect(keys.outstanding.map(\.attempt.input) == [a])
            #expect(backend.sent.map(\.attempt.edge) == [.down])
            #expect(replacement.sent.isEmpty)
        }
    }

    @Test func backendLossBetweenEventsLeavesAllUnsettledOutputsVisible() throws {
        var keys = Keys(start: .knownClear)
        let backend = Fake(game)
        let a = input(), c = input("c")
        #expect(try down(a, in: &keys, via: backend) == .delivered)
        #expect(try down(c, in: &keys, via: backend) == .delivered)
        keys.backendLost()
        let blocked = keys.blocked
        #expect(blocked)
        #expect(keys.follow(.cancel, for: a, via: backend) == .uncertain)
        #expect(keys.follow(.up, for: c, via: backend) == .uncertain)
        #expect(keys.outstanding.map(\.attempt.output) == [.key("b"), .key("c")])
        #expect(backend.sent.map(\.attempt.edge) == [.down, .down])
    }

    @Test func aColdRestartCannotReconstructOrSettleTheMissingDown() throws {
        let backend = Fake(game)
        let a = input()
        do {
            var before = Keys(start: .knownClear)
            #expect(try down(a, in: &before, via: backend) == .delivered)
        }

        var cold = Keys()
        // Even giving the new table the old press token cannot recover the choice or the receipt.
        let blocked = cold.blocked
        #expect(blocked)
        #expect(cold.outstanding.isEmpty)
        #expect(cold.follow(.repeatKey, for: a, via: backend) == .uncertain)
        #expect(cold.follow(.up, for: a, via: backend) == .uncertain)
        #expect(try down(input(), in: &cold, via: backend) == .uncertain)
        #expect(backend.sent.map(\.attempt.edge) == [.down])
        #expect(backend.sent.map(\.attempt.output) == [.key("b")])
    }

    @Test func aRouteThatChangesAtDeliveryCannotReleaseIntoASiblingWindow() throws {
        var keys = Keys(start: .knownClear)
        let backend = Fake(game)
        let a = input()
        #expect(try down(a, in: &keys, via: backend) == .delivered)
        backend.atDelivery = FocusedWindowSession(processID: 42, launchDate: game.launchDate, windowNumber: 8)
        #expect(keys.follow(.up, for: a, via: backend) == .uncertain)
        #expect(backend.sent.map(\.attempt.edge) == [.down])
        #expect(keys.outstanding.map(\.attempt.input) == [a])
    }

    private final class Fake: FocusedKeyDelivery {
        enum Receipt { case exact, missing, stale, wrongRecipient }
        var receipt = Receipt.exact
        var recipient: FocusedWindowSession?
        var atDelivery: FocusedWindowSession?
        var stale: Keys.Evidence?
        var sent: [Keys.Evidence] = []

        init(_ recipient: FocusedWindowSession) {
            self.recipient = recipient
            atDelivery = recipient
        }

        func route(for attempt: Keys.Attempt) -> Keys.Evidence? {
            stale ?? recipient.map { .init(attempt: attempt, recipient: $0) }
        }

        func deliver(_ route: Keys.Evidence) -> Keys.Evidence? {
            // This atomic destination check is an assumption, not a capability of a focus observer.
            guard let atDelivery, atDelivery == route.recipient else { return nil }
            let received = Keys.Evidence(attempt: route.attempt, recipient: atDelivery)
            sent.append(received)
            switch receipt {
            case .exact: return received
            case .missing: return nil
            case .stale: return sent.first
            case .wrongRecipient:
                let sibling = FocusedWindowSession(processID: 42, launchDate: route.recipient.launchDate, windowNumber: 8)!
                return .init(attempt: route.attempt, recipient: sibling)
            }
        }
    }
}
