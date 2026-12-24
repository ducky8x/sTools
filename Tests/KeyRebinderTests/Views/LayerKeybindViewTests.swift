import AppKit
import STDesign
import SwiftUI
import Testing
@testable import KeyRebinder

@MainActor
struct LayerKeybindViewTests {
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
