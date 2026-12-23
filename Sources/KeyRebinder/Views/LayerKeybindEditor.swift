import Observation
import STPlatform

extension KeybindLayer {
    var title: String { "\(mode.title) ▸ \(modifier.title)" }
}

extension KeybindLayer.Mode {
    var title: String { self == .game ? "In game" : "Menus & inventory" }
}

extension KeybindLayer.Modifier {
    var title: String {
        switch self {
        case .normal: "Normal"
        case .shift: "Shift"
        case .option: "Option"
        }
    }
}

/// Selection and the layer being edited last only for this visit. Only the bindings are saved.
@MainActor @Observable
final class LayerKeybindEditor {
    let keyboard: KeyboardLayout
    var layer = KeybindLayer()
    private(set) var selectedKey: KarabinerEvent?
    private let store: SettingsStore
    private var draft: LayerKeybindDraft

    init(keyboard: KeyboardLayout, store: SettingsStore) {
        self.keyboard = keyboard
        self.store = store
        draft = store.load(LayerKeybindDraft.self)
    }

    func select(_ key: KarabinerEvent) {
        guard keyboard.key(for: key) != nil else { return }
        selectedKey = key
    }

    func setOutput(_ key: KarabinerEvent?) {
        guard let selectedKey else { return }
        let previous = draft
        draft.set(key, for: selectedKey, in: layer)
        if draft != previous { store.save(draft) }
    }

    func output(for key: KarabinerEvent) -> LayerKeybindDraft.Output {
        draft.resolve(key, in: layer)
    }

    func cap(for key: KarabinerEvent) -> KeyCapState {
        let result = output(for: key)
        return KeyCapState(
            output: result.source == nil ? nil : KeyLegend.short(for: result.key, layout: keyboard),
            isInherited: result.source != nil && result.source != layer,
            isSelected: key == selectedKey)
    }

    func source(for key: KarabinerEvent) -> String {
        let result = output(for: key)
        guard let source = result.source else { return "Original key · No mapping" }
        if source != layer { return "Inherited from \(source.title)" }
        return result.key == key ? "Original key in \(source.title)" : "Set in \(source.title)"
    }

    func description(of key: KarabinerEvent) -> String {
        let name = KeyNames.name(for: key)
        let output = KeyNames.name(for: output(for: key).key)
        let scope = LayerKeybindDraft.supports(key) ? source(for: key) : "This key can\u{2019}t be edited"
        return "\(name). Output: \(output). \(scope). Draft, not active."
    }
}
