import Foundation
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
    let profile: String?
    var layer = KeybindLayer()
    private(set) var selectedKey: KarabinerEvent?
    private let store: SettingsStore
    private let baseline: [KarabinerEvent: EffectiveBinding]
    private var draft: LayerKeybindDraft

    init(keyboard: KeyboardLayout, store: SettingsStore, profile: String? = nil,
         baseline: [KarabinerEvent: EffectiveBinding] = [:]) {
        self.keyboard = keyboard
        self.store = store
        self.profile = profile
        self.baseline = baseline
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

    func exportMinecraftLayout(chooseDestination: (String) -> URL?) throws {
        let data = try draft.minecraftLayout()
        guard let destination = chooseDestination("sTools-minecraft-layers.tsv") else { return }
        try data.write(to: destination, options: .atomic)
    }

    struct Output {
        let key: KarabinerEvent?
        let source: KeybindLayer?
    }

    func output(for key: KarabinerEvent) -> Output {
        let override = draft.resolve(key, in: layer)
        if let source = override.source { return Output(key: override.key, source: source) }
        guard LayerKeybindDraft.supports(key) else { return Output(key: key, source: nil) }
        let table = KeyTable.shared
        let inherited = EffectiveMapping.output(of: key, in: baseline, table: table)
            .map(table.canonical)
            .flatMap { LayerKeybindDraft.supports($0) ? $0 : nil }
        return Output(key: inherited, source: nil)
    }

    func cap(for key: KarabinerEvent) -> KeyCapState {
        let result = output(for: key)
        let label = result.key.flatMap { output in
            result.source == nil && output == key ? nil : KeyLegend.short(for: output, layout: keyboard)
        }
        return KeyCapState(
            output: label,
            isInherited: label != nil && result.source != layer,
            isSelected: key == selectedKey)
    }

    func source(for key: KarabinerEvent) -> String {
        source(for: key, result: output(for: key))
    }

    private func source(for key: KarabinerEvent, result: Output) -> String {
        guard let output = result.key else { return "Existing rule can’t be previewed as one key" }
        guard let source = result.source else {
            if output != key, let profile { return "Inherited from \(profile)" }
            return "Original key · No mapping"
        }
        if source != layer { return "Inherited from \(source.title)" }
        return output == key ? "Original key in \(source.title)" : "Set in \(source.title)"
    }

    func description(of key: KarabinerEvent) -> String {
        let name = KeyNames.name(for: key)
        let result = output(for: key)
        let scope = LayerKeybindDraft.supports(key) ? source(for: key, result: result) : "This key can\u{2019}t be edited"
        let output = result.key.map { " Output: \(KeyNames.name(for: $0))." } ?? ""
        return "\(name).\(output) \(scope). Draft, not active."
    }
}
