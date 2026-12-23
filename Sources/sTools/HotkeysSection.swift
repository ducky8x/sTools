import AppKit
import STDesign
import STPlatform
import SwiftUI

/// The Hotkeys page under its header (spec 6.1): Where hotkeys work and the key sets, each with every option in view
/// and the sets with what the current one gives each tool, the list of hotkeys (key and actions at a glance), Add
/// Hotkey…, an add/edit editor for each, and Advanced (spec 2.4) with the press confirmation and Also fire while holding
/// Shift or Control (each hotkey works while someone sneaks or sprints, spec 6.1). While hotkeys are off,
/// one strip says so with Turn On; while on, the master switch turns them off. Any key works, alone or with modifiers.
/// What the Key Rebinder knows (which key on the keyboard sends a hotkey's key, what Minecraft uses it for) arrives
/// through `model.hotkeys.advisor`; without one, those lines are simply left out.
struct HotkeysSection: View {
    let model: AppModel
    @State private var editingID: UUID?
    @State private var isAddingNew = false
    @State private var advancedIsOpen: Bool
    /// The key set waiting for the answer to "Replace the keys you set?".
    @State private var pendingKeySet: HotkeyKeySet?

    init(model: AppModel, advancedIsOpen: Bool = false, editingID: UUID? = nil) {
        self.model = model
        _advancedIsOpen = State(initialValue: advancedIsOpen)
        _editingID = State(initialValue: editingID)
    }

    private var hotkeys: HotkeyCenter { model.hotkeys }

    var body: some View {
        // One way to turn hotkeys on while they're off; once on, the switch turns them off again.
        Group {
            if hotkeys.isEnabled {
                STSettingsRow("Hotkeys") {
                    STSwitch(isOn: enabledBinding, label: "Hotkeys")
                }
            } else {
                STRequirementStrip(kind: .warning,
                                   message: Self.offMessage(hasHotkeys: !hotkeys.bindings.isEmpty, scope: hotkeys.scope),
                                   actionTitle: "Turn On", action: { model.hotkeys.isEnabled = true })
                    .padding(.top, 6)
                    .padding(.bottom, 4)
            }
        }
        // The Key Rebinder's advice reads karabiner.json and Minecraft's keybinds (never karabiner_cli): loaded
        // when hotkeys turn on and each time sTools comes back to the front, so it follows edits made elsewhere.
        .task(id: hotkeys.isEnabled) { await prepareAdvice() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await prepareAdvice() }
        }
        // Both choices stay in view, every option at once, rather than behind menus (revision 9).
        let scopeNote = Self.scopeNote(scope: hotkeys.scope, accessibilityGranted: model.accessibilityGranted)
        STChoiceRow("Where hotkeys work by default", showsRule: scopeNote == nil) {
            STSegmented(selection: scopeBinding, options: Self.scopeOptions)
        }
        if let scopeNote {
            HotkeysCaption(scopeNote).hotkeysCaptionRow()
        }
        // One key per tool, in sidebar order; picking a set changes only those, and asks before a key set by hand goes.
        // Nothing is underlined while the keys are Custom.
        STChoiceRow("Key set", showsRule: false) {
            STSegmented(selection: keySetBinding, options: Self.keySetOptions)
        }
        HotkeysCaption(Self.keySetCaption(hotkeys.keySet)).hotkeysCaptionRow()
        .confirmationDialog(
            pendingKeySet.map { Self.keySetQuestion($0) } ?? "", isPresented: keySetQuestionIsShown,
            titleVisibility: .visible, presenting: pendingKeySet,
            actions: { set in
                Button(set == .noKeys ? "Remove" : "Replace", role: .destructive) { model.hotkeys.apply(set) }
                Button("Cancel", role: .cancel) {}
            },
            message: { set in Text(Self.keySetWarning(set, bindings: hotkeys.bindings)) })
        VStack(alignment: .leading, spacing: 0) {
            ForEach(hotkeys.bindings) { binding in
                HotkeyBindingRow(
                    model: model, binding: binding, isEditing: editingID == binding.id,
                    onToggleEdit: {
                        isAddingNew = false
                        editingID = editingID == binding.id ? nil : binding.id
                    })
            }
            if isAddingNew {
                HotkeyEditor(model: model, existing: nil, onDone: { isAddingNew = false })
                    .padding(.vertical, 10)
            }
        }
        if !isAddingNew {
            Button("Add Hotkey\u{2026}") {
                editingID = nil
                isAddingNew = true
            }
            .buttonStyle(STButtonStyle(.secondary))
            .padding(.top, 10)
        }
        if hotkeys.isEnabled {
            STAdvancedDisclosure(isExpanded: $advancedIsOpen) {
                VStack(alignment: .leading, spacing: 0) {
                    STSettingsRow("Show a confirmation") {
                        STSwitch(isOn: confirmationBinding, label: "Show a confirmation")
                    }
                    // Each hotkey also fires with Shift or Control held (spec 6.1): on by default, kept apart from the list.
                    STSettingsRow(Self.alsoFireLabel, showsRule: false) {
                        STSwitch(isOn: alsoFireBinding, label: Self.alsoFireLabel)
                    }
                    if hotkeys.alsoFiresWithShiftOrControl {
                        HotkeysCaption(Self.alsoFireNote)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.bottom, 12)
                    }
                }
            }
            .padding(.top, 14)
        }
    }

    /// Advanced's option for the keys a hotkey also fires with: its name, the spec's.
    static let alsoFireLabel = "Also fire while holding Shift or Control"

    /// What the option leaves out, where it matters: some combinations aren't free to take. ⇧⌘3 is macOS's screenshot,
    /// and the Go menu's ⌃⌘0–⌃⌘6 are sTools' while it is in front.
    static let alsoFireNote = "Skips a combination that another hotkey or macOS already uses, such as \u{21E7}\u{2318}3, and sTools\u{2019} own menu shortcuts while it is in front."

    /// The strip's line while hotkeys are off (the same for either place hotkeys work).
    static func offMessage(hasHotkeys: Bool, scope: HotkeyScope) -> String {
        hasHotkeys ? "Hotkeys are off, so the keys below do nothing." : "Hotkeys are off. Turn them on to switch tools with a key."
    }

    /// The line under Where hotkeys work: sTools recognizes Minecraft by its windows, which takes Accessibility.
    /// Nil when there is nothing to say.
    static func scopeNote(scope: HotkeyScope, accessibilityGranted: Bool) -> String? {
        guard scope == .sToolsAndMinecraft, !accessibilityGranted else { return nil }
        return "Without Accessibility, the app default works only in sTools."
    }

    /// Where hotkeys work, both choices in view.
    static var scopeOptions: [STSegmentedOption<HotkeyScope>] {
        HotkeyScope.appDefaults.map { STSegmentedOption($0, $0.title) }
    }

    /// Every key set in view, in the order the arrow keys cycle through them, each read in words by VoiceOver. While
    /// the keys are Custom (`keySet` is nil) none of them is underlined.
    static var keySetOptions: [STSegmentedOption<HotkeyKeySet?>] {
        HotkeyKeySet.allCases.map { STSegmentedOption(Optional($0), $0.title, spokenTitle: $0.spokenTitle) }
    }

    /// The set's name: the set the tools' own hotkeys follow, or Custom once a key was set by hand.
    static func keySetTitle(_ set: HotkeyKeySet?) -> String { HotkeyKeySet.name(of: set) }

    /// The line under the key sets: what the current set gives each tool, in sidebar order ("⌘1 Crosshair · ⌘2
    /// Start timer · …", each key and action held together by no-break spaces so a narrow column wraps between
    /// them), that None gives none a key, or, while the keys are Custom, whose keys they are. Each key is named by its
    /// action, as the hotkey rows and the editors' chips name it (`HotkeyAction.title`), so one key reads the same
    /// everywhere.
    static func keySetCaption(_ set: HotkeyKeySet?) -> String {
        guard let set else { return "Custom keys. Pick a set to give each tool a key." }
        let keys = HotkeyKeySet.toolActions.compactMap { action in
            set.combo(for: action).map { combo in
                "\(combo.displayString) \(action.title)".replacingOccurrences(of: " ", with: "\u{00A0}")
            }
        }
        return keys.isEmpty ? "No tool has a key yet." : keys.joined(separator: " · ")
    }

    /// The confirmation's title before `set` replaces keys set by hand: "Use ⌃1–⌃5?", "Remove every tool’s key?".
    static func keySetQuestion(_ set: HotkeyKeySet) -> String {
        set == .noKeys ? "Remove every tool\u{2019}s key?" : "Use \(set.title)?"
    }

    /// What picking `set` would take away: "This replaces the key you set for Crosshair (F6)." Other hotkeys stay.
    static func keySetWarning(_ set: HotkeyKeySet, bindings: [HotkeyBinding]) -> String {
        let edits = set.replacedEdits(in: bindings).map { binding in
            "\(toolName(for: binding.actions.first)) (\(binding.combo.displayString))"
        }
        let list = edits.count > 1 ? edits.dropLast().joined(separator: ", ") + " and " + (edits.last ?? "") : (edits.first ?? "")
        let verb = set == .noKeys ? "removes" : "replaces"
        let keys = edits.count > 1 ? "keys" : "key"
        return "This \(verb) the \(keys) you set for \(list). Other hotkeys don\u{2019}t change."
    }

    /// The tool a key set's action belongs to (`ToolID.hotkeyAction`): Start timer is Timer Overlay's, and Screen
    /// Recording's one action is Screen Recording's.
    private static func toolName(for action: HotkeyAction?) -> String {
        guard let action else { return "" }
        return ToolID.allCases.first { $0.hotkeyAction == action }?.title ?? action.title
    }

    /// Picks `set` at once, or asks first when it would replace a key set by hand.
    private func chooseKeySet(_ set: HotkeyKeySet) {
        if set.replacedEdits(in: hotkeys.bindings).isEmpty {
            model.hotkeys.apply(set)
        } else {
            pendingKeySet = set
        }
    }

    private var keySetQuestionIsShown: Binding<Bool> {
        Binding(get: { pendingKeySet != nil }, set: { if !$0 { pendingKeySet = nil } })
    }

    /// The key set the tools' own hotkeys follow, nil while Custom. Picking one goes through `chooseKeySet`, so it may
    /// ask first and leave the keys as they are.
    private var keySetBinding: Binding<HotkeyKeySet?> {
        Binding(get: { model.hotkeys.keySet }, set: { set in if let set { chooseKeySet(set) } })
    }

    private var scopeBinding: Binding<HotkeyScope> {
        Binding(get: { model.hotkeys.scope }, set: { model.hotkeys.scope = $0 })
    }

    private func prepareAdvice() async {
        guard hotkeys.isEnabled else { return }
        await hotkeys.advisor?.prepareAdvice()
    }

    private var enabledBinding: Binding<Bool> {
        Binding(get: { model.hotkeys.isEnabled }, set: { model.hotkeys.isEnabled = $0 })
    }

    private var confirmationBinding: Binding<Bool> {
        Binding(get: { model.hotkeys.showsConfirmation }, set: { model.hotkeys.showsConfirmation = $0 })
    }

    private var alsoFireBinding: Binding<Bool> {
        Binding(get: { model.hotkeys.alsoFiresWithShiftOrControl }, set: { model.hotkeys.alsoFiresWithShiftOrControl = $0 })
    }
}

/// One hotkey in the list: the combination, what it does and what's wrong with it, and an Edit button. Below,
/// only when there is something to say: which key on the keyboard sends it (with Show on Keyboard) and what
/// Minecraft loses to it.
struct HotkeyBindingRow: View {
    let model: AppModel
    let binding: HotkeyBinding
    let isEditing: Bool
    let onToggleEdit: () -> Void
    @Environment(\.stTheme) private var theme

    /// What a row says below its first line, from the Key Rebinder's advice.
    struct Details: Equatable {
        /// "On Caps Lock", "No key on your keyboard sends F20"; nil when the key simply sends itself, or without
        /// the Key Rebinder.
        var placement: String?
        /// Whether Show on Keyboard is offered: the caption names a drawn key that sends the hotkey's key.
        var canShow = false
        /// What Minecraft loses to the hotkey.
        var cautions: [HotkeyNote] = []

        var isEmpty: Bool { placement == nil && cautions.isEmpty }
    }

    /// What VoiceOver calls Show on Keyboard: "Show Option F18 on keyboard", so rows don't all read the same.
    static func showOnKeyboardLabel(for combo: HotkeyCombo) -> String {
        "Show \(HotkeyWording.spokenName(for: combo)) on keyboard"
    }

    /// The placement caption, Show on Keyboard and the cautions for `binding`. While the row is being edited, its
    /// editor shows every note for the combination being recorded, so the row leaves the cautions out.
    static func details(for binding: HotkeyBinding, isEditing: Bool, hotkeys: HotkeyCenter) -> Details {
        let placement = hotkeys.advisor?.placement(of: binding.combo)
        let cautions = isEditing ? [] : hotkeys.notes(for: binding.combo).filter { $0.tone == .caution }
        return Details(placement: placement?.text, canShow: placement?.text != nil && placement?.canShow == true, cautions: cautions)
    }

    var body: some View {
        let details = Self.details(for: binding, isEditing: isEditing, hotkeys: model.hotkeys)
        VStack(alignment: .leading, spacing: 0) {
            summaryLine
                .padding(.top, 12)
                .padding(.bottom, details.isEmpty ? 12 : 6)
            if !details.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if let text = details.placement {
                        HStack(spacing: 12) {
                            HotkeysCaption(text)
                            if details.canShow {
                                Button("Show on Keyboard") { model.showHotkeyOnKeyboard(binding.combo) }
                                    .buttonStyle(STButtonStyle(.quiet))
                                    .accessibilityLabel(Self.showOnKeyboardLabel(for: binding.combo))
                            }
                        }
                    }
                    ForEach(Array(details.cautions.enumerated()), id: \.offset) { _, caution in
                        STNoteLine(caution)
                    }
                }
                .padding(.bottom, 12)
            }
            if isEditing {
                HotkeyEditor(model: model, existing: binding, onDone: onToggleEdit)
                    .padding(.leading, 12)
                    .padding(.bottom, 10)
            }
        }
        .overlay(alignment: .bottom) {
            if !isEditing {
                Rectangle().fill(STColor.rule).frame(height: 1).accessibilityHidden(true)
            }
        }
        // A hotkey that switches Karabiner's profile says when its profile is gone or none can be switched to, so the
        // profiles are read when its row appears and each time sTools comes back to the front.
        .task(id: binding.profileAction) {
            if binding.profileAction != nil { await model.hotkeys.advisor?.refreshProfiles() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard binding.profileAction != nil else { return }
            Task { await model.hotkeys.advisor?.refreshProfiles() }
        }
    }

    /// The row's first line. VoiceOver reads it as one element ("Option F18: Crosshair and NBB Overlay. Refused
    /// by macOS."), with Edit as its own button.
    private var summaryLine: some View {
        HStack(alignment: .center, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Text(binding.combo.displayString)
                    .stStyle(.label)
                    .foregroundStyle(STColor.ink)
                Spacer(minLength: 16)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(HotkeyWording.summary(binding.actions))
                        .stStyle(.body)
                        .foregroundStyle(theme.inkSecondary)
                    HotkeysCaption(Self.scopeSummary(for: binding, appDefault: model.hotkeys.scope))
                }
                .multilineTextAlignment(.trailing)
                if let note = statusNote {
                    Text(note)
                        .stStyle(.caption)
                        .foregroundStyle(STColor.danger)
                        .multilineTextAlignment(.trailing)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Self.spokenDescription(for: binding, appDefault: model.hotkeys.scope, problem: statusNote))
            Button(isEditing ? "Done" : "Edit") { onToggleEdit() }
                .buttonStyle(STButtonStyle(.quiet))
                .accessibilityLabel(isEditing ? "Done editing \(spokenName)" : "Edit \(spokenName)")
        }
    }

    private var statusNote: String? { Self.statusNote(for: binding, in: model.hotkeys) }

    /// What keeps `binding` from working, for its row and VoiceOver: its key (`HotkeyStatus`), else its Karabiner profile
    /// ("No profile named “Minecraft”", "Karabiner-Elements isn’t running"), as the Key Rebinder last read them.
    static func statusNote(for binding: HotkeyBinding, in hotkeys: HotkeyCenter) -> String? {
        let profiles = hotkeys.advisor?.profiles ?? .withoutKeyRebinder
        return HotkeyWording.statusNote(hotkeys.status(of: binding.id), for: binding, profiles: profiles, inList: true)
    }

    private var spokenName: String { HotkeyWording.spokenName(for: binding.combo) }

    static func scopeSummary(for binding: HotkeyBinding, appDefault: HotkeyScope) -> String {
        binding.scopeOverride?.title ?? "App default: \(appDefault.title)"
    }

    static func spokenDescription(for binding: HotkeyBinding, appDefault: HotkeyScope, problem: String?) -> String {
        let spokenName = HotkeyWording.spokenName(for: binding.combo)
        let summary = HotkeyWording.spokenSummary(binding.actions)
        let scope = "Scope: \(scopeSummary(for: binding, appDefault: appDefault))"
        let sentences = [summary.isEmpty ? spokenName : "\(spokenName): \(summary)", scope, problem].compactMap { $0 }
        return sentences.map { $0.hasSuffix(".") ? $0 : $0 + "." }.joined(separator: " ")
    }
}

/// Adds or edits one hotkey: record any key or combination, read what it would take away, pick its actions and,
/// under them, a Karabiner profile to switch to. A tool has one key of its own (spec 6.1), and so does a profile, so a
/// save that would add a second key for one action alone asks first, and Replace gives the action's own key the new one
/// instead.
struct HotkeyEditor: View {
    let model: AppModel
    let existing: HotkeyBinding?
    let onDone: () -> Void

    @State private var shortcut: STShortcut?
    /// The tools' actions, one chip each.
    @State private var actions: Set<HotkeyAction>
    /// The Karabiner profile row's choice: nil for None.
    @State private var profile: HotkeyProfileAction?
    @State private var scopeOverride: HotkeyScope?
    /// The tool's own hotkey a save would duplicate, with the key it would get instead: the question's subject.
    @State private var replacing: Replacement?

    /// What Save did.
    enum SaveResult: Equatable {
        /// The hotkey was saved, in its sidebar place when it's a tool's own.
        case saved
        /// Nothing was saved: it would be a second key for this tool's own hotkey's action, so the editor asks first.
        case asksToReplace(HotkeyBinding)
    }

    /// A tool's own hotkey and the key Replace would give it.
    struct Replacement: Equatable {
        let own: HotkeyBinding
        let combo: HotkeyCombo
        let scope: HotkeyScopeEdit
    }

    init(model: AppModel, existing: HotkeyBinding?, onDone: @escaping () -> Void) {
        self.model = model
        self.existing = existing
        self.onDone = onDone
        _shortcut = State(initialValue: existing?.combo.asSTShortcut)
        _actions = State(initialValue: Set(existing?.actions.filter { $0.profileAction == nil } ?? []))
        _profile = State(initialValue: existing?.profileAction)
        _scopeOverride = State(initialValue: existing?.scopeOverride)
    }

    static let scopeLabel = "Where this hotkey works"

    static var scopeOptions: [STSegmentedOption<HotkeyScope?>] {
        [STSegmentedOption(nil, "Use app default")] + HotkeyScope.allCases.map { STSegmentedOption(Optional($0), $0.title) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            STShortcutRecorder(shortcut: $shortcut, label: "Key or combination", validate: validate)
                .frame(maxWidth: 260)
            if let combo = shortcut?.hotkeyCombo {
                let notes = model.hotkeys.notes(for: combo, scope: scopeOverride ?? model.hotkeys.scope)
                if !notes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                            STNoteLine(note)
                        }
                    }
                }
            }
            STLabeledChips(HotkeyWording.actionChipsLabel) {
                STChips(selection: $actions, options: HotkeyAction.allCases.map { STSegmentedOption($0, $0.title) },
                        label: HotkeyWording.actionChipsLabel)
            }
            HotkeyProfileRow(selection: $profile, profiles: model.hotkeys.advisor?.profiles ?? .withoutKeyRebinder)
            STChoiceRow(Self.scopeLabel, showsRule: false) {
                STSegmented(selection: $scopeOverride, options: Self.scopeOptions)
            }
            if scopeOverride == nil {
                HotkeysCaption("App default: \(model.hotkeys.scope.title)")
            } else if scopeOverride == .minecraftOnly, !model.accessibilityGranted {
                HotkeysCaption("Minecraft-only hotkeys need Accessibility.")
            }
            HStack(spacing: 14) {
                Button("Save Hotkey") { save() }
                    .buttonStyle(STButtonStyle(.primary))
                    .disabled(shortcut == nil || chosen.isEmpty)
                if existing != nil {
                    Button("Delete") { delete() }
                        .buttonStyle(STButtonStyle(.secondary))
                }
            }
        }
        .confirmationDialog(
            replacing.map { HotkeyWording.replaceOwnKeyQuestion($0.own, with: $0.combo) } ?? "",
            isPresented: replaceQuestionIsShown, titleVisibility: .visible, presenting: replacing,
            actions: { replacement in
                Button("Replace", role: .destructive) { replace(replacement) }
                Button("Cancel", role: .cancel) {}
            },
            message: { replacement in
                let retained = replacement.own.scopeOverride ?? existing?.scopeOverride
                let resulting = replacement.scope.applied(to: retained)
                let warning = HotkeyWording.replaceOwnKeyWarning(replacement.own, with: replacement.combo)
                Text(retained == nil && resulting == nil ? warning
                     : warning + " Scope after replacement: \(resulting?.title ?? "Use app default").")
            })
        // The profile row lists Karabiner's profiles as they are now, read without loading karabiner.json.
        .task { await model.hotkeys.advisor?.refreshProfiles() }
    }

    /// Everything the hotkey would do: the chips' actions and the profile row's choice.
    private var chosen: Set<HotkeyAction> {
        profile.map { actions.union([.profile($0)]) } ?? actions
    }

    /// Saves `combo` and `actions` (kept in the editors' order: the chips', then a profile) on `existing`, or as a new
    /// hotkey, unless that would add a second key for one action alone: then nothing changes, and that action's own
    /// hotkey comes back for the question (`HotkeyCenter.ownHotkeyReplaced(bySaving:editing:)`).
    static func save(_ combo: HotkeyCombo, actions: Set<HotkeyAction>, existing: HotkeyBinding?,
                     scope: HotkeyScopeEdit = .keep, in hotkeys: HotkeyCenter) -> SaveResult {
        let ordered = HotkeyAction.pickerOrder(actions)
        if let own = hotkeys.ownHotkeyReplaced(bySaving: ordered, editing: existing?.id) { return .asksToReplace(own) }
        if let existing {
            hotkeys.update(existing.id, combo: combo, actions: ordered, scope: scope)
        } else {
            hotkeys.add(combo: combo, actions: ordered, scopeOverride: scope.applied(to: nil))
        }
        return .saved
    }

    /// Replace: `own`, a tool's own hotkey, gets `combo`, and `existing`, the hotkey that was being edited into that
    /// tool's action, goes.
    static func replace(_ own: HotkeyBinding, with combo: HotkeyCombo, editing existing: HotkeyBinding?,
                        scope: HotkeyScopeEdit = .keep, in hotkeys: HotkeyCenter) {
        guard let action = own.actions.first else { return }
        hotkeys.replaceOwnHotkey(for: action, with: combo, removing: existing?.id, scope: scope)
    }

    private var replaceQuestionIsShown: Binding<Bool> {
        Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } })
    }

    /// While recording, only real problems refuse a key: a duplicate, a combination macOS keeps, or a key sTools
    /// doesn't know. Everything else is a note.
    private func validate(_ candidate: STShortcut) -> String? {
        let combo = candidate.hotkeyCombo
        guard let conflict = model.hotkeys.conflict(for: combo, excluding: existing?.id), conflict != .noActions else { return nil }
        return HotkeyWording.conflictText(conflict, combo: combo, inList: false)
    }

    private func save() {
        guard let shortcut else { return }
        let combo = shortcut.hotkeyCombo
        let scope: HotkeyScopeEdit = scopeOverride == existing?.scopeOverride ? .keep : .set(scopeOverride)
        switch Self.save(combo, actions: chosen, existing: existing, scope: scope, in: model.hotkeys) {
        case .saved: onDone()
        case .asksToReplace(let own): replacing = Replacement(own: own, combo: combo, scope: scope)
        }
    }

    private func replace(_ replacement: Replacement) {
        Self.replace(replacement.own, with: replacement.combo, editing: existing, scope: replacement.scope, in: model.hotkeys)
        onDone()
    }

    private func delete() {
        guard let existing else { return }
        model.hotkeys.remove(existing.id)
        onDone()
    }
}

private extension View {
    /// A caption that finishes a row of the Hotkeys page: the row's rule under it.
    func hotkeysCaptionRow() -> some View {
        padding(.bottom, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) {
                Rectangle().fill(STColor.rule).frame(height: 1).accessibilityHidden(true)
            }
    }
}

/// A tertiary caption that wraps instead of truncating.
private struct HotkeysCaption: View {
    private let text: String
    @Environment(\.stTheme) private var theme

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .stStyle(.caption)
            .foregroundStyle(theme.inkTertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension STNoteLine {
    /// A hotkey note in the house style: a caution leads with the danger dot.
    init(_ note: HotkeyNote) {
        switch note.tone {
        case .note: self.init(note.text, tone: .note)
        case .caution: self.init(note.text, tone: .caution)
        }
    }
}

extension STShortcut {
    var hotkeyCombo: HotkeyCombo { HotkeyCombo(keyCode: keyCode, modifierRawValue: modifiers.rawValue) }
}

extension HotkeyCombo {
    var asSTShortcut: STShortcut { STShortcut(keyCode: keyCode, modifiers: STShortcutModifiers(rawValue: modifiers.rawValue)) }
}
