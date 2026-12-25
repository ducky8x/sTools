import AppKit
import STDesign
import SwiftUI
import Testing
@testable import KeyRebinder

@MainActor
struct FocusedPreviewTests {
    let target = FocusedTarget.application(name: "Editor", bundleID: "org.example.Editor")
    let config = #"{"profiles":[{"name":"P","selected":true},{"name":"Typing","simple_modifications":[{"from":{"key_code":"a"},"to":[{"key_code":"b"}]}]}]}"#

    @Test(arguments: [680, 760])
    func previewFitsThePageWithLongNamesAndReducedMotion(windowWidth: Int) async throws {
        STFont.register()
        let source = String(repeating: "Long profile ", count: 6)
        let rig = try HotkeyViewRig(config: config.replacingOccurrences(of: "Typing", with: source))
        defer { rig.remove() }
        await rig.prepare(hotkeysOn: false)
        let keyboard = try #require(rig.controller.layout)
        // Sidebar, divider and PageContainer insets.
        let width = CGFloat(windowWidth - 236 - 1 - 2 * 36)
        for scale in [1.0, 1.3] {
            let theme = STTheme(textScale: scale, motionMode: .reduced, soundsEnabled: false)
            func render(_ target: FocusedTarget) throws -> Data {
                let pane = FocusedLayoutPane(controller: rig.controller, keyboard: keyboard, target: target, source: source)
                    .environment(\.stTheme, theme).environment(\.stSoundPlayer, .silent)
                    .background(STColor.background)
                let size = NSHostingController(rootView: pane).sizeThatFits(in: CGSize(width: width, height: 2_000))
                #expect(size.width <= width)
                #expect(size.height < 2_000)
                let host = NSHostingView(rootView: pane.frame(width: width).fixedSize(horizontal: false, vertical: true))
                host.appearance = NSAppearance(named: .darkAqua)
                host.setFrameSize(host.fittingSize)
                host.layoutSubtreeIfNeeded()
                #expect(host.bounds.width == width)
                #expect(host.bounds.height > 150)
                #expect(host.window == nil)
                let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                return try #require(rep.representation(using: .png, properties: [:]))
            }
            let app = try render(.application(name: String(repeating: "Editor ", count: 9), bundleID: "org.example.Editor"))
            let game = try render(.minecraft)
            #expect(!app.isEmpty && app != game)
        }
    }

    @Test func disabledAppMonitoringIsNotMistakenForARuleConflict() async throws {
        let root = try JSONValue.parse(config).setting("global", ["accessibility_monitoring": ["frontmost_application": false]])
        let rig = try HotkeyViewRig(config: root.serialized())
        defer { rig.remove() }
        await rig.prepare(hotkeysOn: false)
        let preview = FocusedPreview(controller: rig.controller, target: target, source: "Typing")
        #expect(preview.issues == ["Karabiner-Elements can\u{2019}t confirm which app is in front. Check its app monitoring settings."])
        #expect(try JSONValue.parse(String(contentsOf: rig.configURL, encoding: .utf8)) == root)
    }

    @Test func unavailableAndConflictingTargetsExplainWhyTheyCannotBeApplied() async throws {
        let rig = try HotkeyViewRig(config: config)
        defer { rig.remove() }
        await rig.prepare(hotkeysOn: false)
        let controller = rig.controller
        func issues(_ target: FocusedTarget) -> String {
            FocusedPreview(controller: controller, target: target, source: "Typing").issues.joined(separator: " ")
        }
        #expect(issues(.minecraft).contains("game window"))
        #expect(issues(.application(name: "Launcher", bundleID: "net.minecraft.launcher")).contains("game window"))
        #expect(issues(.application(name: "Missing", bundleID: "")).contains("bundle identifier"))
        controller.requirement = .notRunning
        #expect(issues(target).contains("Karabiner-Elements"))
        controller.requirement = .ready
        let root = try ConfigAccess.updateProfile(JSONValue.parse(config), named: "P") {
            $0.setting("simple_modifications", [TestConfig.parse(TestConfig.pair("z", "a"))])
        }
        try Data(root.serialized().utf8).write(to: rig.configURL)
        await controller.reloadConfig()
        #expect(issues(target).contains("conflict"))
        #expect(FocusedPreview(controller: controller, target: target, source: "P").issues.joined().contains("global"))
        controller.releaseLoadedFile()
        #expect(FocusedPreview(controller: controller, target: target, source: "Typing").outputs.isEmpty)
    }

    @Test func previewUsesItsOwnLayoutAndNeverSwitchesOrEditsTheGlobalProfile() async throws {
        let rig = try HotkeyViewRig(config: config)
        defer { rig.remove() }
        await rig.prepare(hotkeysOn: false)
        let controller = rig.controller
        let keyboard = try #require(controller.layout)
        controller.selectedKey = .key("x")
        let preview = FocusedPreview(controller: controller, target: target, source: "Typing")
        #expect(preview.scope == "Only while Editor is focused")
        #expect(preview.status == "Preview only · Not active")
        #expect(preview.issues.isEmpty)
        #expect(preview.cap(.key("a"), keyboard: keyboard) == KeyCapState(output: "B"))
        #expect(preview.cap(.key("b"), keyboard: keyboard) == KeyCapState())
        #expect(preview.description(of: .key("a")) == "A. Preview from Typing: B. Not active.")
        #expect(preview.description(of: .key("b")) == "B. No mapping in this preview. Not active.")
        #expect(controller.selectedKey == .key("x"))
        #expect(controller.currentProfile == "P")
        #expect(controller.binding(for: .key("a")) == nil)
        #expect(try String(contentsOf: rig.configURL, encoding: .utf8) == config)
    }
}
