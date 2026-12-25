import AppKit
import STDesign
import SwiftUI
import Testing
@testable import KeyRebinder

@MainActor
struct LayerKeybindViewTests {
    @Test func minecraftExportWritesOnlySavedOverridesToChosenFile() async throws {
        let rig = try HotkeyViewRig(config: HotkeyViewRig.profile([("e", "r")]), connected: false)
        defer { rig.remove() }
        let controller = rig.controller
        await controller.refresh()
        controller.chooseLayout(shape: .ansi, formFactor: .laptop)
        controller.openLayerEditor()
        let editor = try #require(controller.layerEditor)
        editor.select(.key("q"))
        editor.layer = .init(mode: .menus, modifier: .option)
        editor.setOutput(.key("z"))
        editor.layer = .init(modifier: .shift)
        editor.setOutput(.key("q"))
        editor.layer = .init()
        editor.setOutput(.key("w"))
        editor.select(.key("a"))
        editor.setOutput(.key("b"))
        controller.closeLayerEditor()
        controller.openLayerEditor()
        let reopened = try #require(controller.layerEditor)
        #expect(reopened.output(for: .key("e")).key == .key("r"))
        let destination = rig.directory.appending(path: "chosen.tsv")
        try reopened.exportMinecraftLayout { name in
            #expect(name == "sTools-minecraft-layers.tsv")
            return destination
        }
        let expected = """
        stools-minecraft-layers-v1
        game\tnormal\ta\tb
        game\tnormal\tq\tw
        game\tshift\tq\tq
        menus\toption\tq\tz
        """ + "\n"
        #expect(try Data(contentsOf: destination) == Data(expected.utf8))
    }

    @Test func minecraftExportHandlesCancellationAndWriteFailure() throws {
        let rig = try HotkeyViewRig(config: nil, connected: false)
        defer { rig.remove() }
        rig.controller.chooseLayout(shape: .ansi, formFactor: .laptop)
        rig.controller.openLayerEditor()
        let editor = try #require(rig.controller.layerEditor)
        let before = try FileManager.default.contentsOfDirectory(atPath: rig.directory.path).sorted()
        try editor.exportMinecraftLayout { _ in nil }
        #expect(try FileManager.default.contentsOfDirectory(atPath: rig.directory.path).sorted() == before)
        let missing = rig.directory.appending(path: "missing/layout.tsv")
        #expect(throws: CocoaError.self) { try editor.exportMinecraftLayout { _ in missing } }
        #expect(!FileManager.default.fileExists(atPath: missing.path))
    }

    @Test func minecraftExportRejectsNonlettersBeforeOpeningSavePanel() async throws {
        let rig = try HotkeyViewRig(config: nil, connected: false)
        defer { rig.remove() }
        await rig.controller.refresh()
        rig.controller.chooseLayout(shape: .ansi, formFactor: .laptop)
        rig.controller.openLayerEditor()
        let editor = try #require(rig.controller.layerEditor)
        editor.select(.key("a"))
        editor.setOutput(.key("b"))
        editor.layer = .init(mode: .menus, modifier: .option)
        for (input, output) in [("q", "f3"), ("delete_or_backspace", "q")] {
            editor.select(.key(input))
            editor.setOutput(.key(output))
            do {
                try editor.exportMinecraftLayout { _ in
                    Issue.record("Asked for a destination for an unsupported draft")
                    return nil
                }
                Issue.record("Expected export to fail")
            } catch {
                #expect(error.localizedDescription.contains("a–z"))
                #expect(error.localizedDescription.contains(editor.layer.title))
            }
            #expect(editor.output(for: .key(input)).key == .key(output))
            editor.setOutput(nil)
        }
    }

    @Test(arguments: [680, 760])
    func layerInspectorFitsAndReflectsTheSelectedKey(windowWidth: Int) async throws {
        STFont.register()
        let rig = try HotkeyViewRig(config: HotkeyViewRig.profile([("e", "r")]), connected: false)
        defer { rig.remove() }
        let controller = rig.controller
        controller.chooseLayout(shape: .ansi, formFactor: .laptop)
        await controller.refresh()
        // Subtract the sidebar, divider and page insets.
        let width = CGFloat(windowWidth - 236 - 1 - 2 * 36)
        for scale in [1.0, 1.3] {
            controller.openLayerEditor()
            let editor = try #require(controller.layerEditor)
            let theme = STTheme(textScale: scale, motionMode: .reduced, soundsEnabled: false)
            func render() throws -> Data {
                let page = LayerKeybindPane(editor: editor, close: {})
                    .environment(\.stTheme, theme).environment(\.stSoundPlayer, .silent)
                    .background(STColor.background)
                let size = NSHostingController(rootView: page).sizeThatFits(in: CGSize(width: width, height: 2_000))
                #expect(size.width <= width && size.height < 2_000)
                let host = NSHostingView(rootView: page.frame(width: width).fixedSize(horizontal: false, vertical: true))
                host.appearance = NSAppearance(named: .darkAqua)
                host.setFrameSize(host.fittingSize)
                host.layoutSubtreeIfNeeded()
                #expect(host.window == nil)
                let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
                host.cacheDisplay(in: host.bounds, to: rep)
                return try #require(rep.representation(using: .png, properties: [:]))
            }
            editor.layer.mode = .menus
            let empty = try render()
            editor.select(.key("e"))
            #expect(editor.cap(for: .key("e")).output == "R")
            #expect(editor.cap(for: .key("e")).isInherited)
            let baseline = try render()
            #expect(baseline != empty)
            editor.setOutput(.key("delete_or_backspace"))
            let selected = try render()
            #expect(selected != baseline)
            editor.layer.modifier = .option
            let inherited = try render()
            #expect(inherited != selected)
            editor.layer.modifier = .normal
            editor.setOutput(nil)
            #expect(editor.cap(for: .key("e")).output == "R")
            controller.closeLayerEditor()
        }
    }
}
