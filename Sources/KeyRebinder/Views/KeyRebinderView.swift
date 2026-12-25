import AppKit
import STDesign
import SwiftUI

/// Everything below the Key Rebinder's page header (spec 5.5).
public struct KeyRebinderView: View {
    @Bindable private var controller: KeyRebinderController
    private let showsHotkeys: Bool
    private let openHotkeys: (() -> Void)?
    @State private var ruleBeingEdited: RuleSheetItem?
    @State private var previewsLayout = false
    @State private var monitor = KeyEventMonitor()
    @Environment(\.stTheme) private var theme

    /// - Parameters:
    ///   - showsHotkeys: whether the page shows sTools hotkeys (spec 5.5.2, 5.5.3): rings on keys, the key panel's
    ///     Hotkeys part, hotkey findings and their dots, the tester's hotkey sentence, Advanced ▸ Show hotkeys.
    ///     False in the Prologue's trial.
    ///   - openHotkeys: opens the app's Hotkeys page, from the key panel's Change… and a key a rule drives; nil leaves
    ///     those buttons out.
    public init(controller: KeyRebinderController, showsHotkeys: Bool = true, openHotkeys: (() -> Void)? = nil) {
        self.controller = controller
        self.showsHotkeys = showsHotkeys
        self.openHotkeys = openHotkeys
    }

    /// The Checker section shows while the checker is on, with `karabiner.json` loaded or with hotkey findings to
    /// list (those need no file).
    static func showsFindings(controller: KeyRebinderController, showsHotkeys: Bool) -> Bool {
        controller.settings.checkerEnabled
            && (controller.hasLoadedConfig || (showsHotkeys && !controller.derived.hotkeyFindings.isEmpty))
    }

    /// Everything but the keyboard keeps the app's usual reading width; the page around it is wider so the
    /// keyboard can be drawn big enough to use.
    private static let columnWidth: CGFloat = 640

    /// The id of the selected key's panel, for the app to scroll to it (Show on Keyboard on the Hotkeys page).
    public nonisolated static let keyPanelScrollID = "keyRebinder.keyPanel"

    public var body: some View {
        if showsHotkeys, let editor = controller.layerEditor {
            LayerKeybindPane(editor: editor, close: controller.closeLayerEditor)
                .onDisappear {
                    if controller.layerEditor === editor { controller.closeLayerEditor() }
                }
        } else {
            profilePage
        }
    }

    private var profilePage: some View {
        VStack(alignment: .leading, spacing: 20) {
            strips.frame(maxWidth: Self.columnWidth, alignment: .leading)
            if showsHotkeys, controller.layout != nil, controller.pendingEdit == nil {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { editorButtons }.fixedSize()
                    VStack(alignment: .leading, spacing: 10) { editorButtons }
                }
            }
            if previewsLayout, controller.pendingEdit == nil, let layout = controller.layout {
                FocusedLayoutPane(controller: controller, keyboard: layout, source: controller.currentProfile ?? "")
            } else if let layout = controller.layout {
                KeyboardPlate(controller: controller, layout: layout, showsHotkeys: showsHotkeys)
                VStack(alignment: .leading, spacing: 20) {
                    if let key = controller.selectedKey {
                        KeyEditorPanel(controller: controller, key: key, showsHotkeys: showsHotkeys, openHotkeys: openHotkeys) {
                            ruleBeingEdited = RuleSheetItem(index: $0)
                        }
                        .id(Self.keyPanelScrollID)
                    }
                    if Self.showsFindings(controller: controller, showsHotkeys: showsHotkeys) {
                        FindingsSection(controller: controller, showsHotkeyFindings: showsHotkeys)
                    }
                    if controller.hasLoadedConfig {
                        FnKeysSection(controller: controller)
                        ComplexRulesSection(controller: controller) { ruleBeingEdited = RuleSheetItem(index: $0) }
                    }
                }
                .frame(maxWidth: Self.columnWidth, alignment: .leading)
            } else {
                LayoutChooser(controller: controller).frame(maxWidth: Self.columnWidth, alignment: .leading)
            }
            if !previewsLayout {
                KeyRebinderSettingsSection(controller: controller, showsHotkeys: showsHotkeys)
                    .frame(maxWidth: Self.columnWidth, alignment: .leading)
            }
        }
        .task { await controller.refresh() }
        .onAppear {
            controller.startWatching()
            monitor.start(route)
        }
        .onDisappear {
            previewsLayout = false
            monitor.stop()
            controller.stopWatching()
            controller.isTesting = false
            controller.isCapturingOutput = false
            controller.releaseLoadedFile()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await controller.refresh() }
        }
        .sheet(item: $ruleBeingEdited) { item in
            // A sheet is a window of its own, so it gets its own motion root.
            RuleEditorSheet(controller: controller, index: item.index).stMotionRoot(theme)
        }
    }

    @ViewBuilder private var editorButtons: some View {
        if !previewsLayout {
            Button("Edit Layer Keybinds", action: controller.openLayerEditor)
                .buttonStyle(STButtonStyle(.secondary))
                .disabled(!controller.canOpenLayerEditor)
        }
        Button(previewsLayout ? "Close Layout Preview" : "Preview an App Layout\u{2026}") { previewsLayout.toggle() }
            .buttonStyle(STButtonStyle(.secondary))
            .disabled(!previewsLayout && (controller.isBusy || controller.isTesting || controller.isCapturingOutput))
    }

    // MARK: Status

    @ViewBuilder private var strips: some View {
        if let requirement = controller.requirement, !requirement.isReady {
            STRequirementStrip(kind: .warning, message: requirement.fixText, actionTitle: actionTitle(for: requirement)) {
                act(on: requirement)
            }
        }
        if controller.configIsSymbolicLink {
            STRequirementStrip(kind: .warning, message:
                "karabiner.json is a symbolic link. Karabiner-Elements doesn\u{2019}t reload a linked file, so sTools shows it but won\u{2019}t change it.")
        } else if controller.requirement == .ready, let problem = controller.configProblem {
            STRequirementStrip(kind: .error, message: problem, actionTitle: "Check Again") {
                Task { await controller.refresh() }
            }
        }
        if let pending = controller.pendingEdit {
            PendingEditBanner(summary: pending.summary, isBusy: controller.isBusy) {
                Task { await controller.confirmPendingEdit() }
            } discard: {
                Task { await controller.discardPendingEdit() }
            }
        }
        if let error = controller.errorMessage {
            STRequirementStrip(kind: .error, message: error, actionTitle: "Dismiss") { controller.dismissError() }
        }
    }

    private func actionTitle(for requirement: KarabinerRequirement) -> String {
        switch requirement {
        case .notInstalled: "Get Karabiner-Elements\u{2026}"
        case .notRunning, .versionTooOld: "Open Karabiner-Elements"
        case .configUnreadable, .ready: "Check Again"
        }
    }

    private func act(on requirement: KarabinerRequirement) {
        switch requirement {
        case .notInstalled:
            if let url = URL(string: "https://karabiner-elements.pqrs.org/") { NSWorkspace.shared.open(url) }
        case .notRunning, .versionTooOld:
            NSWorkspace.shared.openApplication(at: KarabinerProbes.defaultAppURL, configuration: NSWorkspace.OpenConfiguration())
        case .configUnreadable, .ready:
            Task { await controller.refresh() }
        }
    }

    // MARK: Key presses

    /// Keys keyboard navigation needs: Tab and Shift-Tab move focus, Space presses the focused control.
    private static let navigationKeys: Set<KarabinerEvent> = [.key("tab"), .key("spacebar"), .key("left_shift"), .key("right_shift")]

    /// Whether the page leaves `press` to keyboard navigation instead of selecting its key on the plate. With keyboard
    /// navigation on (System Settings ▸ Keyboard ▸ Keyboard navigation, `NSApp.isFullKeyboardAccessEnabled`), Tab,
    /// Shift-Tab and Space move focus and press buttons here as everywhere in sTools, so every control, the key
    /// panel's Hotkeys part included, is reachable from the keyboard. Those keys are then selected by clicking them.
    /// Test keys and Press… still take every key.
    static func leavesToKeyboardNavigation(_ press: KeyPress, keyboardNavigation: Bool, controller: KeyRebinderController) -> Bool {
        guard keyboardNavigation, !controller.isTesting, !controller.isCapturingOutput else { return false }
        return navigationKeys.contains(KeyTable.shared.canonical(press.event))
    }

    private func route(_ press: KeyPress, _ event: NSEvent) -> Bool {
        guard !previewsLayout else { return false }
        let window = event.window
        let isBusy = window?.firstResponder is NSText || window?.sheetParent != nil || window?.isMainWindow == false
            || Self.leavesToKeyboardNavigation(press, keyboardNavigation: NSApp.isFullKeyboardAccessEnabled, controller: controller)
        let used = controller.handle(press, commandHeld: event.modifierFlags.contains(.command), isBusy: isBusy)
        // Caps Lock never reports a release, so the tester lets go of it shortly after.
        if controller.isTesting, case .down(let key, _) = press, event.type == .flagsChanged,
           event.keyCode == KeyEventMonitor.capsLockKeyCode {
            Task {
                try? await Task.sleep(for: .milliseconds(200))
                controller.testerReleased(key)
            }
        }
        return used
    }
}

/// `karabiner.json` changed on disk after sTools read it: the plate shows the edit applied to the new file,
/// and nothing is written until the user says so (spec 5.5.3, step 2).
private struct PendingEditBanner: View {
    let summary: String
    let isBusy: Bool
    let save: () -> Void
    let discard: () -> Void

    @Environment(\.stTheme) private var theme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            Text("karabiner.json changed since sTools read it. The keyboard below shows your change (\(summary)) applied to the new file. Nothing is saved yet.")
                .stStyle(.body).foregroundStyle(STColor.ink).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Save This", action: save).buttonStyle(STButtonStyle(.primary)).disabled(isBusy)
                Button("Discard", action: discard).buttonStyle(STButtonStyle(.secondary)).disabled(isBusy)
            }
        }
        .padding(14)
        .background(STColor.surface, in: shape)
        .overlay { shape.strokeBorder(theme.accentStroke, lineWidth: 1) }
        .accessibilityElement(children: .contain)
    }
}
