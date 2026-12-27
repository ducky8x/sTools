import Foundation
import Testing
@testable import KeyRebinder

struct FocusedLayoutTests {
    @Test func neverCompilesAPartialOrAmbiguousImport() {
        let pair = TestConfig.pair("a", "b")
        let valid = "[\(pair)]"
        let invalid = [
            TestConfig.profile(simple: valid, devices: #"[{"simple_modifications":[{}]}]"#),
            TestConfig.profile(simple: valid, rules: "[\(TestConfig.rule("foreign", TestConfig.swap("c", "d")))]"),
            TestConfig.profile(simple: valid, fn: "[\(TestConfig.pair("f3", "a"))]"),
            TestConfig.parse(#"{"profiles":[{"name":"P","simple_modifications":\#(valid)},{"name":"P"}]}"#),
            TestConfig.parse(#"{"profiles":[{"name":"P","simple_modifications":\#(valid),"simple_modifications":[]}]}"#),
        ] + ["{}", TestConfig.pair("a", "c"), TestConfig.pair("z", "b"), TestConfig.pair("c", "left_shift"),
             TestConfig.pair("c", "nonsense"), TestConfig.pair("c", "c"),
             #"{"from":{"key_code":"q"},"to":[{"key_code":"d"},{"key_code":"e"}]}"#,
             #"{"from":{"key_code":"q"},"to":[{"key_code":"d"}],"unknown":true}"#
        ].map { TestConfig.profile(simple: "[\(pair),\($0)]") }
        for root in invalid {
            let layout = FocusedLayout(in: root, source: "P")
            #expect(layout.rule(for: .application(name: "Editor", bundleID: "org.example.Editor"), id: UUID()) == nil)
        }
    }

    @Test func invalidPatternsAndGameProxiesCannotProduceRules() {
        let layout = FocusedLayout(in: TestConfig.profile(simple: "[\(TestConfig.pair("a", "b"))]"), source: "P")
        #expect(layout.rule(for: .minecraft, id: UUID()) == nil)
        for id in ["", ".", "org..Editor", "org.foo.*", "org.foo|bar", "org.foo\n", "java", "net.java.openjdk.java",
                   "com.oracle.java.JavaAppletPlugin", "org.prismlauncher.PrismLauncher", "com.mojang.minecraftlauncher", "net.minecraft.client"] {
            #expect(layout.rule(for: .application(name: "Editor", bundleID: id), id: UUID()) == nil, "\(id)")
        }
        #expect(layout.rule(for: .application(name: "Minecraft", bundleID: "org.example.Unknown"), id: UUID()) == nil)
    }

    @Test func onlyTheExactBundleMatchesEveryImportedMapping() throws {
        let root = TestConfig.profile(simple: "[\(TestConfig.pair("a", "b")), \(TestConfig.pair("z", "9"))]")
        let layout = FocusedLayout(in: root, source: "P")
        let target = FocusedTarget.application(name: "Editor", bundleID: "org.example.Editor-2")
        let rule = try #require(layout.rule(for: target, id: UUID()))
        let entries = try #require(rule["manipulators"]?.arrayValue)
        #expect(entries.count == 2)
        for (entry, pair) in zip(entries, [("a", "b"), ("z", "9")]) {
            let expected: JSONValue = [
                "type": "basic", "from": ["key_code": .string(pair.0), "modifiers": ["optional": ["any"]]],
                "to": [["key_code": .string(pair.1)]],
                "conditions": [["type": "frontmost_application_if", "bundle_identifiers": [#"^org\.example\.Editor-2$"#]]],
            ]
            #expect(entry.semanticallyEquals(expected))
            let regex = try #require(entry["conditions"]?[index: 0]?["bundle_identifiers"]?[index: 0]?.stringValue)
            for observed in ["org.example.Editor-2", "orgXexample.Editor-2", "org.example.Editor-2.helper", "xorg.example.Editor-2", ""] {
                #expect((observed.range(of: regex, options: .regularExpression) != nil) == (observed == "org.example.Editor-2"))
            }
        }
    }
}
