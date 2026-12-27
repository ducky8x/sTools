import AppKit
import STDesign
import STPlatform
import SwiftUI
import Testing
@testable import sTools

private let f6 = HotkeyCombo(keyCode: 97, modifiers: [])
private let f7 = HotkeyCombo(keyCode: 98, modifiers: [])
private let ctrlOptC = HotkeyCombo(keyCode: 8, modifiers: [.control, .option])

/// "⌘1 Crosshair", as the Hotkeys page lists a hotkey.
@MainActor
private func listing(_ hotkeys: HotkeyCenter) -> [String] {
    hotkeys.bindings.map { "\($0.combo.displayString) \(HotkeyWording.summary($0.actions))" }
}

/// A new install's ⌘1–⌘5, with a hotkey that does two things after them.
@MainActor
private final class EditorFixture {
    let harness = Harness(hotkeys: nil)
    var hotkeys: HotkeyCenter { harness.model.hotkeys }
    let custom: HotkeyBinding

    init() {
        let id = harness.model.hotkeys.add(combo: ctrlOptC, actions: [.toggle(.nbbOverlay), .toggle(.crosshair)])
        custom = harness.model.hotkeys.bindings.first { $0.id == id }!
    }
}

/// The Hotkeys page's editor, behind Add Hotkey… and each row's Edit (spec 6.1): what Save and Replace do to the list.
@MainActor
@Suite("Hotkeys page editor")
struct HotkeyEditorTests {
    @Test func savingWithoutChangingTheKeyOrActionsKeepsTheStoredOrder() {
        let multi = HotkeyBinding(combo: ctrlOptC, actions: [.toggle(.nbbOverlay), .toggle(.crosshair)], scopeOverride: .minecraftOnly)
        let own = HotkeyBinding(combo: f6, actions: [.startTimer])
        let stored = [multi, own]
        let harness = Harness(hotkeys: HotkeySettings(isEnabled: true, bindings: stored))
        let hotkeys = harness.model.hotkeys
        #expect(HotkeyEditor.save(multi.combo, actions: Set(multi.actions), existing: multi, in: hotkeys) == .saved)
        #expect(hotkeys.bindings == stored, "selecting a scope must not implicitly sort old bindings or their actions")
    }

    @Test func savingAndClearingScopeReconcilesTheKeyWithoutMovingTheBinding() throws {
        let scoped = HotkeyBinding(combo: ctrlOptC, actions: [.startTimer, .toggle(.crosshair)], scopeOverride: .minecraftOnly)
        let own = HotkeyBinding(combo: f6, actions: [.startStopRecording])
        let registrar = FakeHotkeyRegistrar()
        let harness = Harness(hotkeyRegistrar: registrar, hotkeys: HotkeySettings(isEnabled: true, bindings: [scoped, own]))
        let center = harness.model.hotkeys
        #expect(registrar.registered[scoped.id] == nil)
        #expect(HotkeyEditor.save(scoped.combo, actions: Set(scoped.actions), existing: scoped,
                                  scope: .set(.everywhere), in: center) == .saved)
        var expected = scoped
        expected.scopeOverride = .everywhere
        #expect(center.bindings == [expected, own])
        #expect(registrar.registered[scoped.id] == scoped.combo)

        center.setFrontApp(.other)
        try #require(registrar.registered[scoped.id] != nil)
        #expect(HotkeyEditor.save(expected.combo, actions: Set(expected.actions), existing: expected,
                                  scope: .set(nil), in: center) == .saved)
        expected.scopeOverride = nil
        #expect(center.bindings == [expected, own])
        #expect(registrar.registered.isEmpty)
    }

    @Test func aNewBindingInheritsUnlessAnOverrideIsChosen() {
        let harness = Harness()
        let hotkeys = harness.model.hotkeys
        #expect(HotkeyEditor.save(f6, actions: [.startTimer], existing: nil, in: hotkeys) == .saved)
        #expect(HotkeyEditor.save(f7, actions: [.profile(.next)], existing: nil, scope: .set(.everywhere), in: hotkeys) == .saved)
        #expect(hotkeys.bindings.map(\.scopeOverride) == [nil, .everywhere])
    }

    @Test func replacingAnOwnHotkeyKeepsItsScopeUnlessTheEditorChangesIt() throws {
        let own = HotkeyBinding(combo: f6, actions: [.startTimer], scopeOverride: .minecraftOnly)
        let harness = Harness(hotkeys: HotkeySettings(isEnabled: true, bindings: [own]))
        let hotkeys = harness.model.hotkeys
        #expect(HotkeyEditor.save(f7, actions: [.startTimer], existing: nil, in: hotkeys) == .asksToReplace(own))
        HotkeyEditor.replace(own, with: f7, editing: nil, in: hotkeys)
        let moved = try #require(hotkeys.bindings.first)
        #expect(moved.id == own.id)
        #expect(moved.scopeOverride == .minecraftOnly)
        HotkeyEditor.replace(moved, with: f6, editing: nil, scope: .set(.everywhere), in: hotkeys)
        #expect(hotkeys.bindings == [HotkeyBinding(id: own.id, combo: f6, actions: [.startTimer], scopeOverride: .everywhere)])
    }

    @Test func replacingAnInheritedKeyDoesNotDiscardTheDraftBindingsOverride() {
        let own = HotkeyBinding(combo: f6, actions: [.startTimer])
        let edited = HotkeyBinding(combo: f7, actions: [.toggle(.crosshair), .startTimer], scopeOverride: .minecraftOnly)
        let registrar = FakeHotkeyRegistrar()
        let harness = Harness(hotkeyRegistrar: registrar, hotkeys: HotkeySettings(isEnabled: true, bindings: [own, edited], scope: .everywhere))
        let hotkeys = harness.model.hotkeys
        hotkeys.setFrontApp(.other)
        #expect(HotkeyEditor.save(f7, actions: [.startTimer], existing: edited, in: hotkeys) == .asksToReplace(own))
        HotkeyEditor.replace(own, with: f7, editing: edited, in: hotkeys)
        #expect(hotkeys.bindings == [HotkeyBinding(id: own.id, combo: f7, actions: [.startTimer], scopeOverride: .minecraftOnly)])
        #expect(registrar.registered.isEmpty, "replacing a key must not widen a scoped shortcut to the browser")
    }

    @Test func theScopeChoicesAndMultiActionSummaryHaveSpokenLabels() {
        #expect(HotkeyEditor.scopeLabel == "Where this hotkey works")
        #expect(HotkeyEditor.scopeOptions.map(\.value) == [nil, .minecraftOnly, .sToolsAndMinecraft, .everywhere])
        #expect(HotkeyEditor.scopeOptions.map(\.accessibilityTitle) == ["Use app default", "Minecraft only", "In sTools and Minecraft", "Everywhere"])
        let binding = HotkeyBinding(combo: f6, actions: [.toggle(.crosshair), .toggle(.nbbOverlay)], scopeOverride: .minecraftOnly)
        #expect(HotkeyBindingRow.spokenDescription(for: binding, appDefault: .everywhere, problem: nil)
            == "F6: Crosshair and NBB Overlay. Scope: Minecraft only.")
        #expect(HotkeyBindingRow.scopeSummary(for: HotkeyBinding(combo: f7, actions: [.startTimer]), appDefault: .everywhere)
            == "App default: Everywhere")
    }

    @Test(arguments: [680.0, 760.0]) func theScopePickerDrawsItsSelectionAtWindowWidth(_ width: CGFloat) throws {
        _ = STFont.register()
        let harness = Harness()
        harness.model.theme.textScale = 1.25
        // Sidebar, divider, page insets and the inline editor's indent in the actual window.
        let editorWidth = width - 236 - 1 - 72 - 12
        let window = NSWindow(contentRect: CGRect(x: -9000, y: -9000, width: width, height: 500),
                              styleMask: .borderless, backing: .buffered, defer: true)
        window.appearance = NSAppearance(named: .darkAqua)
        var images = Set<Data>()
        for scope in HotkeyScope.allCases {
            let binding = HotkeyBinding(combo: f6, actions: [.startTimer, .toggle(.crosshair)], scopeOverride: scope)
            let host = NSHostingView(rootView: HotkeyEditor(model: harness.model, existing: binding, onDone: {})
                .frame(width: editorWidth, alignment: .leading)
                .environment(\.stTheme, harness.model.theme)
                .environment(\.stSoundPlayer, STSoundPlayer.silent))
            window.contentView?.addSubview(host)
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            host.layoutSubtreeIfNeeded()
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            #expect(host.frame.width == editorWidth)
            #expect(distinctColors(in: bitmap) > 20)
            images.insert(try #require(bitmap.representation(using: .png, properties: [:])))
            host.removeFromSuperview()
        }
        #expect(!window.isVisible)
        #expect(images.count == 3, "each explicit selection draws differently")
    }

    /// Add Hotkey… for a tool's action alone, while the tool has its key: Save changes nothing and asks, and Replace
    /// gives the tool's key the new one, so the Hotkeys page still lists one Crosshair row, in Crosshair's place.
    @Test func addingASecondKeyForAToolAsksAndReplaceKeepsOneRow() throws {
        let fixture = EditorFixture()
        let hotkeys = fixture.hotkeys
        let before = hotkeys.bindings
        let crosshairKey = try #require(ToolHotkey.own(for: .toggle(.crosshair), in: before))
        #expect(HotkeyEditor.save(f6, actions: [.toggle(.crosshair)], existing: nil, in: hotkeys) == .asksToReplace(crosshairKey))
        #expect(hotkeys.bindings == before, "nothing saved before the answer")

        HotkeyEditor.replace(crosshairKey, with: f6, editing: nil, in: hotkeys)
        #expect(listing(hotkeys) == ["F6 Crosshair", "⌘2 Start timer", "⌘3 NBB Overlay", "⌘4 Screen Recording",
                                     "⌘5 Window Backdrop", "⌃⌥C NBB Overlay + Crosshair"])
        #expect(ToolHotkey.own(for: .toggle(.crosshair), in: hotkeys.bindings)?.id == crosshairKey.id)
    }

    /// Screen Recording has one setting: a second key for it alone asks the same way.
    @Test func aSecondScreenRecordingKeyAsksToo() throws {
        let fixture = EditorFixture()
        let hotkeys = fixture.hotkeys
        let recordingKey = try #require(ToolHotkey.own(for: .startStopRecording, in: hotkeys.bindings))
        #expect(HotkeyEditor.save(f6, actions: [.startStopRecording], existing: nil, in: hotkeys) == .asksToReplace(recordingKey))
        HotkeyEditor.replace(recordingKey, with: f6, editing: nil, in: hotkeys)
        #expect(hotkeys.bindings.filter { $0.actions == [.startStopRecording] }.map(\.combo) == [f6])
        #expect(ToolHotkey.sharedText(for: .startStopRecording, in: hotkeys.bindings) == nil)
    }

    /// Editing a hotkey into a tool's action alone asks too, and Replace removes it: its key goes to the tool's own.
    @Test func editingIntoASecondKeyAsksAndReplaceRemovesTheEditedHotkey() throws {
        let fixture = EditorFixture()
        let hotkeys = fixture.hotkeys
        let custom = fixture.custom
        let timerKey = try #require(ToolHotkey.own(for: .startTimer, in: hotkeys.bindings))
        #expect(HotkeyEditor.save(f7, actions: [.startTimer], existing: custom, in: hotkeys) == .asksToReplace(timerKey))
        HotkeyEditor.replace(timerKey, with: f7, editing: custom, in: hotkeys)
        #expect(listing(hotkeys) == ["⌘1 Crosshair", "F7 Start timer", "⌘3 NBB Overlay", "⌘4 Screen Recording", "⌘5 Window Backdrop"])
    }

    /// What needs no question saves at once, in sidebar order: a tool's own key given a new key keeps its place, a
    /// hotkey that does several things goes after the tools' own, and a tool without a key gets one in its place.
    @Test func everythingElseSavesAtOnceInSidebarOrder() throws {
        let fixture = EditorFixture()
        let hotkeys = fixture.hotkeys
        let custom = fixture.custom
        let crosshairKey = try #require(ToolHotkey.own(for: .toggle(.crosshair), in: hotkeys.bindings))
        #expect(HotkeyEditor.save(f6, actions: [.toggle(.crosshair)], existing: crosshairKey, in: hotkeys) == .saved)
        #expect(HotkeyEditor.save(f7, actions: [.startStopRecording, .toggle(.windowBackdrop)], existing: nil, in: hotkeys) == .saved)
        #expect(listing(hotkeys) == ["F6 Crosshair", "⌘2 Start timer", "⌘3 NBB Overlay", "⌘4 Screen Recording",
                                     "⌘5 Window Backdrop", "⌃⌥C NBB Overlay + Crosshair", "F7 Screen Recording + Window Backdrop"])

        hotkeys.remove(try #require(ToolHotkey.own(for: .toggle(.nbbOverlay), in: hotkeys.bindings)).id)
        #expect(HotkeyEditor.save(ctrlOptC, actions: [.toggle(.nbbOverlay)], existing: custom, in: hotkeys) == .saved)
        #expect(listing(hotkeys) == ["F6 Crosshair", "⌘2 Start timer", "⌃⌥C NBB Overlay", "⌘4 Screen Recording",
                                     "⌘5 Window Backdrop", "F7 Screen Recording + Window Backdrop"])
    }
}
