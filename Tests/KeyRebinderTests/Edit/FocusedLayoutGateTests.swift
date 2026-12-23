import Foundation
import Testing
@testable import KeyRebinder

struct FocusedLayoutGateTests {
    private let launch = Date(timeIntervalSince1970: 1_700_000_000)
    private let now = ContinuousClock.now

    @Test func aPositiveObservationBelongsOnlyToTheTargetedPressWithinItsDeadline() throws {
        let enrolled = try #require(FocusedWindowSession(processID: 42, launchDate: launch, windowNumber: 7))
        let gate = FocusedLayoutGate(enrolled: enrolled)
        let press = FocusedLayoutGate.Press(key: .key("a"), targetPID: 42, receivedAt: now)
        func sample(_ event: FocusedLayoutGate.Press, after delay: Duration) -> FocusedLayoutGate.Confirmation {
            .init(press: event, startedAt: now + delay, frontmostPID: 42, focusedWindowMatches: [enrolled])
        }

        let positive = sample(press, after: .milliseconds(1))
        #expect(gate.accepts(press, confirmation: positive, now: now + .milliseconds(2)))
        #expect(!gate.accepts(press, confirmation: positive, now: now + .milliseconds(5)))
        #expect(!gate.accepts(press, confirmation: positive, now: now))
        #expect(!gate.accepts(press, confirmation: sample(press, after: .nanoseconds(-1)), now: now))

        // Even a second down in the same clock tick cannot borrow the first one's confirmation.
        let next = FocusedLayoutGate.Press(key: .key("a"), targetPID: 42, receivedAt: now)
        #expect(!gate.accepts(next, confirmation: positive, now: now + .milliseconds(2)))
        for pid: Int32? in [43, 0, nil] {
            let other = FocusedLayoutGate.Press(key: .key("a"), targetPID: pid, receivedAt: now)
            #expect(!gate.accepts(other, confirmation: sample(other, after: .zero), now: now))
        }
    }

    @Test func unresolvedIdentitiesCannotBeEnrolledOrConfirmed() {
        for date: Date? in [nil, .distantFuture, .distantPast, Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: .nan)] {
            #expect(FocusedWindowSession(processID: 42, launchDate: date, windowNumber: 7) == nil)
        }
        #expect(FocusedWindowSession(processID: 0, launchDate: launch, windowNumber: 7) == nil)
        #expect(FocusedWindowSession(processID: -1, launchDate: launch, windowNumber: 7) == nil)
        #expect(FocusedWindowSession(processID: 42, launchDate: launch, windowNumber: 0) == nil)
    }

    @Test func onlyTheEnrolledLaunchAndWindowCanAcceptAPress() throws {
        let enrolled = try #require(FocusedWindowSession(processID: 42, launchDate: launch, windowNumber: 7))
        let gate = FocusedLayoutGate(enrolled: enrolled)
        let press = FocusedLayoutGate.Press(key: .key("a"), targetPID: 42, receivedAt: now)
        func accepts(_ windows: [FocusedWindowSession], frontmostPID: Int32? = 42) -> Bool {
            let confirmation = FocusedLayoutGate.Confirmation(press: press, startedAt: now, frontmostPID: frontmostPID,
                                                             focusedWindowMatches: windows)
            return gate.accepts(press, confirmation: confirmation, now: now)
        }

        let sameJVM = try #require(FocusedWindowSession(processID: 42, launchDate: launch, windowNumber: 8))
        let relaunched = try #require(FocusedWindowSession(processID: 42, launchDate: launch.addingTimeInterval(1), windowNumber: 7))
        let otherApp = try #require(FocusedWindowSession(processID: 43, launchDate: launch, windowNumber: 7))
        #expect(accepts([enrolled]))
        #expect(!accepts([sameJVM]))
        #expect(!accepts([relaunched]))
        #expect(!accepts([otherApp]))
        #expect(!accepts([enrolled], frontmostPID: 43))
        #expect(!accepts([enrolled], frontmostPID: nil))
        #expect(!accepts([]))
        #expect(!accepts([enrolled, sameJVM]))
        #expect(!accepts([enrolled, enrolled]))
        #expect(!gate.accepts(press, confirmation: nil, now: now))
    }
}
