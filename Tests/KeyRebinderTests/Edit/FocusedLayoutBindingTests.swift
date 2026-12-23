import Foundation
import Testing
@testable import KeyRebinder

struct FocusedLayoutBindingTests {
    private let launch = Date(timeIntervalSince1970: 1_700_000_000)

    private func config(global: JSONValue = TestConfig.profile(), extra: String = "") -> JSONValue {
        let source: JSONValue = ["name": "Layout", "simple_modifications": TestConfig.parse("[\(TestConfig.pair("a", "b"))\(extra)]")]
        return ConfigAccess.replacingProfiles(global, with: ConfigAccess.profiles(in: global) + [source])
    }

    @Test func aBindingRejectsPartialImportsAndUncertainGlobalPriority() throws {
        let game = try #require(FocusedWindowSession(processID: 42, launchDate: launch, windowNumber: 7))
        let twoSelected = try ConfigAccess.updateProfile(config(), named: "Layout") { $0.setting("selected", true) }
        let ambiguous = try ConfigAccess.updateProfile(config(), named: "P") { $0.setting("selected", "yes") }
        let foreign = TestConfig.rule("Incoming", TestConfig.swap("x", "a"))
        for root in [
            config(extra: ",{}"), twoSelected, ambiguous,
            config(global: TestConfig.profile(simple: "[\(TestConfig.pair("x", "a"))]")),
            config(global: TestConfig.profile(devices: #"[{"simple_modifications":[\#(TestConfig.pair("b", "x"))]}]"#)),
            config(global: TestConfig.profile(rules: "[\(foreign)]")),
            config(global: TestConfig.profile(rules: "{}")),
        ] {
            #expect(FocusedLayoutBinding(in: root, source: "Layout", enrolled: game) == nil)
        }
        let global = TestConfig.profile(simple: "[\(TestConfig.pair("a", "b"))]")
        #expect(FocusedLayoutBinding(in: global, source: "P", enrolled: game) == nil)
        #expect(FocusedLayoutBinding(in: global, source: "Missing", enrolled: game) == nil)
    }

    @Test func aConfirmationCannotSelectAnotherKeysOutput() throws {
        let game = try #require(FocusedWindowSession(processID: 42, launchDate: launch, windowNumber: 7))
        let root = config(extra: ",\(TestConfig.pair("c", "d"))")
        let binding = try #require(FocusedLayoutBinding(in: root, source: "Layout", enrolled: game))
        let now = ContinuousClock.now
        let first = FocusedLayoutGate.Press(key: .key("a"), targetPID: 42, receivedAt: now)
        let second = FocusedLayoutGate.Press(key: .key("c"), targetPID: 42, receivedAt: now)
        let focus = FocusedLayoutGate.Confirmation(press: first, startedAt: now, frontmostPID: 42, focusedWindowMatches: [game])
        #expect(binding.replacement(forNewDown: first, confirmation: focus, availability: .ready, now: now) == .key("b"))
        #expect(binding.replacement(forNewDown: second, confirmation: focus, availability: .ready, now: now) == nil)
    }

    @Test func lossOfReadinessOverridesEvenAnExactConfirmation() throws {
        let game = try #require(FocusedWindowSession(processID: 42, launchDate: launch, windowNumber: 7))
        let binding = try #require(FocusedLayoutBinding(in: config(), source: "Layout", enrolled: game))
        let now = ContinuousClock.now
        let press = FocusedLayoutGate.Press(key: .key("a"), targetPID: 42, receivedAt: now)
        let focus = FocusedLayoutGate.Confirmation(press: press, startedAt: now, frontmostPID: 42, focusedWindowMatches: [game])
        for state: FocusedLayoutBinding.Availability in [.disabled, .authorizationLost, .backendUnavailable, .configurationChanged] {
            #expect(binding.replacement(forNewDown: press, confirmation: focus, availability: state, now: now) == nil)
        }
    }

    @Test func focusSwitchesOnlyTheNewDownDecisionNeverTheManualProfile() throws {
        let root = config(global: TestConfig.profile(simple: "[\(TestConfig.pair("x", "y"))]"))
        let game = try #require(FocusedWindowSession(processID: 42, launchDate: launch, windowNumber: 7))
        let sibling = try #require(FocusedWindowSession(processID: 42, launchDate: launch, windowNumber: 8))
        let editor = try #require(FocusedWindowSession(processID: 90, launchDate: launch, windowNumber: 9))
        let binding = try #require(FocusedLayoutBinding(in: root, source: "Layout", enrolled: game))
        func replacement(_ key: String, in window: FocusedWindowSession?) -> KarabinerEvent? {
            let now = ContinuousClock.now
            let press = FocusedLayoutGate.Press(key: .key(key), targetPID: window?.processID, receivedAt: now)
            let confirmation = window.map {
                FocusedLayoutGate.Confirmation(press: press, startedAt: now, frontmostPID: $0.processID, focusedWindowMatches: [$0])
            }
            return binding.replacement(forNewDown: press, confirmation: confirmation, availability: .ready, now: now)
        }

        #expect(replacement("a", in: game) == .key("b"))
        #expect(replacement("a", in: sibling) == nil)
        #expect(replacement("a", in: editor) == nil)
        #expect(replacement("a", in: nil) == nil)
        #expect(replacement("a", in: game) == .key("b"))
        #expect(replacement("x", in: game) == nil)
        #expect(KarabinerConfig(root: root).selectedProfileName == "P")
    }
}
