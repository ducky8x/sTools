import Foundation
import Testing
@testable import KeyRebinder

struct FocusedRulePlanTests {
    private let target = FocusedTarget.application(name: "Editor", bundleID: "org.example.Editor")
    private let foreign = TestConfig.rule("Unrelated", TestConfig.swap("q", "w"))

    @Test func monitoringLossBlocksNewRulesButNeverPreventsRemoval() throws {
        let base = config(TestConfig.profile())
        let plan = try FocusedRulePlan(in: base, target: target, source: "Layout", destination: "P")
        let installed = try plan.applying(to: base)
        let disabled: JSONValue = ["accessibility_monitoring": ["frontmost_application": false]]
        let malformed: JSONValue = ["accessibility_monitoring": ["frontmost_application": "true"]]
        for global in [disabled, malformed, .null, ["accessibility_monitoring": []]] {
            let changed = base.setting("global", global)
            #expect(throws: FocusedRulePlan.Problem.self) { try plan.applying(to: changed) }
            #expect(try plan.removing(from: installed.setting("global", global)) == changed)
        }
        let enabled: JSONValue = ["accessibility_monitoring": ["frontmost_application": true, "focused_window": false]]
        #expect(try plan.applying(to: base.setting("global", enabled)) == installed.setting("global", enabled))
    }

    @Test func removingLeavesNoNewEmptyContainersAndKeepsLaterForeignSettings() throws {
        let empty = config(TestConfig.profile())
        let parameters: JSONValue = ["parameters": ["basic.to_if_alone_timeout_milliseconds": 300]]
        let withSettings = try ConfigAccess.updateProfile(empty, named: "P") { $0.setting("complex_modifications", parameters) }
        for root in [empty, withSettings] {
            let plan = try FocusedRulePlan(in: root, target: target, source: "Layout", destination: "P")
            let installed = try plan.applying(to: root)
            #expect(try plan.removing(from: installed) == root)
            let edited = try ConfigAccess.updateProfile(installed, named: "P") {
                $0.setting("complex_modifications", parameters.setting("rules", $0["complex_modifications"]?["rules"]))
            }
            #expect(try plan.removing(from: edited) == withSettings)
        }
    }

    @Test func neverAdoptsACopyOrOverwritesAnExternalEdit() async throws {
        let root = config(TestConfig.profile(rules: "[]"))
        let plan = try FocusedRulePlan(in: root, target: target, source: "Layout", destination: "P")
        let installed = try plan.applying(to: root)
        let rule = try #require(RebindEditor.rule(in: installed, profile: "P", at: 0))
        let copy = try RebindEditor.duplicateProfile(in: installed, name: "P", as: "Copy")
        let doubled = try ConfigAccess.updateProfile(installed, named: "P") {
            $0.setting("complex_modifications", ["rules": [rule, rule]])
        }
        let modified = try RebindEditor.replaceRule(in: installed, profile: "P", at: 0, with: rule.setting("foreign", true))
        for ambiguous in [copy, doubled, modified] {
            #expect(throws: FocusedRulePlan.Problem.self) { try plan.removing(from: ambiguous) }
            #expect(throws: FocusedRulePlan.Problem.self) { try plan.applying(to: ambiguous) }
        }
        let switched = try ConfigAccess.updateProfile(root, named: "Other") { $0.setting("selected", true) }
        #expect(throws: FocusedRulePlan.Problem.self) { try plan.applying(to: switched) }
        #expect(throws: FocusedRulePlan.Problem.self) {
            try FocusedRulePlan(in: installed, target: target, source: "Other", destination: "P")
        }
        try await withTempDirectory { directory in
            let rig = try StoreRig(directory, text: installed.serialized())
            _ = try await rig.store.load()
            let edited = installed.setting("unrelated", 42)
            try Data(edited.serialized().utf8).write(to: rig.configURL)
            let result = try await rig.store.apply { try plan.removing(from: $0) }
            guard case .changedExternally(let preview) = result else { Issue.record("Expected preview"); return }
            #expect(preview.root == root.setting("unrelated", 42))
            #expect(rig.configText == edited.serialized())
            try Data(modified.serialized().utf8).write(to: rig.configURL)
            await #expect(throws: FocusedRulePlan.Problem.self) {
                try await rig.store.apply(confirm: true) { try plan.removing(from: $0) }
            }
            #expect(rig.configText == modified.serialized())
            #expect(rig.backupNames().isEmpty)
        }
    }

    private func config(_ base: JSONValue) -> JSONValue {
        let layout: JSONValue = ["name": "Layout", "simple_modifications": [TestConfig.parse(TestConfig.pair("a", "b"))]]
        let other: JSONValue = ["name": "Other", "simple_modifications": [TestConfig.parse(TestConfig.pair("c", "d"))]]
        return ConfigAccess.replacingProfiles(base, with: ConfigAccess.profiles(in: base) + [layout, other])
    }

    @Test func conflictsBlockBothPreviewAndFreshDiskApply() throws {
        let initial = config(TestConfig.profile())
        let plan = try FocusedRulePlan(in: initial, target: target, source: "Layout", destination: "P")
        let incoming = TestConfig.pair("x", "a")
        let wildcard = #"{"type":"basic","from":{"any":"key_code"},"to":[{"key_code":"z"}]}"#
        for base in [
            TestConfig.profile(simple: "[\(incoming)]"),
            TestConfig.profile(simple: "[\(TestConfig.pair("a", "z"))]"),
            TestConfig.profile(devices: #"[{"simple_modifications":[\#(incoming)]}]"#),
            TestConfig.profile(fn: "[\(TestConfig.pair("f3", "b"))]"),
            TestConfig.profile(rules: "[\(TestConfig.rule("Other", TestConfig.swap("a", "z")))]"),
            TestConfig.profile(rules: "[\(TestConfig.rule("Other", wildcard))]"),
            TestConfig.profile(rules: "[null]"), TestConfig.profile(simple: "{}"),
            TestConfig.profile(rules: "{}"), TestConfig.profile(devices: "[null]"),
        ] {
            let root = config(base)
            #expect(throws: FocusedRulePlan.Problem.self) { try plan.applying(to: root) }
            #expect(throws: FocusedRulePlan.Problem.self) {
                try FocusedRulePlan(in: root, target: target, source: "Layout", destination: "P")
            }
        }
        let changed = try ConfigAccess.updateProfile(initial, named: "Layout") { $0.setting("simple_modifications", []) }
        #expect(throws: FocusedRulePlan.Problem.self) { try plan.applying(to: changed) }
        #expect(throws: FocusedRulePlan.Problem.self) {
            try FocusedRulePlan(in: initial, target: target, source: "Layout", destination: "Layout")
        }
    }

    @Test func installUpdateAndRemoveKeepForeignRulesAndBackUpTheOriginalBytes() async throws {
        let root = config(TestConfig.profile(rules: "[\(foreign)]"))
        let plan = try FocusedRulePlan(in: root, target: target, source: "Layout", destination: "P")
        try await withTempDirectory { directory in
            let bytes = root.serialized() + "\n\n"
            let rig = try StoreRig(directory, text: bytes)
            _ = try await rig.store.load()
            guard case .written(let installed, let backup) = try await rig.store.apply({ try plan.applying(to: $0) }) else {
                Issue.record("Missing write"); return
            }
            #expect(try Data(contentsOf: backup) == Data(bytes.utf8))
            #expect(changedPaths(root, installed.root) == ["profiles[0].complex_modifications.rules"])
            #expect(RebindEditor.rule(in: installed.root, profile: "P", at: 0) == TestConfig.parse(foreign))
            #expect(try await rig.store.apply { try plan.applying(to: $0) } == .unchanged(config: installed))
            #expect(rig.backupNames().count == 1)
            let update = try FocusedRulePlan(in: installed.root, target: target, source: "Other", destination: "P", replacing: plan)
            let updated = try await rig.store.apply { try update.applying(to: $0) }
            guard case .written(let changed, _) = updated else { Issue.record("Missing update"); return }
            let before = RebindEditor.rule(in: installed.root, profile: "P", at: 1)
            let after = RebindEditor.rule(in: changed.root, profile: "P", at: 1)
            #expect(before?["description"] == after?["description"])
            #expect(after?["manipulators"]?[index: 0]?["to"] == [["key_code": "d"]])
            _ = try await rig.store.apply { try update.removing(from: $0) }
            #expect(try JSONValue.parse(rig.configText) == root)
            #expect(try update.removing(from: root) == root)
        }
    }
}
