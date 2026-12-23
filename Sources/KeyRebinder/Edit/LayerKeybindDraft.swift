import STPlatform

struct KeybindLayer: Codable, Equatable, Sendable {
    enum Mode: String, Codable, CaseIterable { case game, menus }
    enum Modifier: String, Codable, CaseIterable { case normal, shift, option }

    var mode: Mode = .game
    var modifier: Modifier = .normal
}

/// One local draft, independent of the keyboard preferences and Karabiner profiles.
public struct LayerKeybindDraft: SettingsDocument {
    public static let name = "layerKeybindDraft"
    public static let version = 1
    public static var defaultValue: Self { Self() }

    /// The picker, edits and decoded files all accept the same single keyboard keys.
    static func supports(_ event: KarabinerEvent) -> Bool {
        let table = KeyTable.shared
        guard case .key = event, let entry = table.entry(for: event) else { return false }
        return entry.canBeSource && entry.canBeTarget && !table.isModifier(event)
            && table.virtualKeyCode(for: event) != nil && table.canonical(event) == event
    }

    private struct Key: RawRepresentable, Codable, Equatable {
        let rawValue: String

        init?(rawValue: String) {
            guard LayerKeybindDraft.supports(.key(rawValue)) else { return nil }
            self.rawValue = rawValue
        }
    }

    private struct Binding: Codable, Equatable {
        let layer: KeybindLayer
        let input: Key
        let output: Key
    }

    private var bindings: [Binding] = []

    /// A binding to the input itself means Original key. Only a missing binding can inherit.
    mutating func set(_ output: KarabinerEvent?, for event: KarabinerEvent, in layer: KeybindLayer) {
        guard case .key(let code) = event, let input = Key(rawValue: code) else { return }
        let replacement: Binding?
        if let output {
            guard case .key(let name) = output, let key = Key(rawValue: name) else { return }
            replacement = Binding(layer: layer, input: input, output: key)
        } else {
            replacement = nil
        }
        bindings.removeAll { $0.layer == layer && $0.input == input }
        if let replacement { bindings.append(replacement) }
    }

    struct Output: Equatable {
        let key: KarabinerEvent
        let source: KeybindLayer?
    }

    func resolve(_ input: KarabinerEvent, in layer: KeybindLayer) -> Output {
        func binding(in candidate: KeybindLayer) -> Binding? {
            bindings.last { $0.layer == candidate && .key($0.input.rawValue) == input }
        }
        let original = Output(key: input, source: nil)
        let local = binding(in: layer)
        guard let match = local ?? (layer.modifier == .normal ? nil : binding(in: KeybindLayer(mode: layer.mode)))
        else { return original }
        return Output(key: .key(match.output.rawValue), source: match.layer)
    }
}
