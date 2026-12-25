import Foundation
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

    private enum MinecraftExportError: LocalizedError {
        case unsupported(KeybindLayer, String, String)
        case duplicate(KeybindLayer, String)

        var errorDescription: String? {
            switch self {
            case let .unsupported(layer, input, output):
                "\(layer.title): \(input) → \(output) can’t be exported. Use only letters a–z for both keys."
            case let .duplicate(layer, input):
                "\(layer.title) has more than one output for \(input). Reset that key and choose one output."
            }
        }
    }

    func minecraftLayout() throws -> Data {
        func isLetter(_ code: String) -> Bool {
            code.utf8.count == 1 && code.utf8.allSatisfy { (97...122).contains($0) }
        }
        // At most 26 unique inputs per layer across six layers, well below 8192 bytes.
        var text = "stools-minecraft-layers-v1\n"
        for mode in KeybindLayer.Mode.allCases {
            for modifier in KeybindLayer.Modifier.allCases {
                let layer = KeybindLayer(mode: mode, modifier: modifier)
                let rows = bindings.filter { $0.layer == layer }.sorted { $0.input.rawValue < $1.input.rawValue }
                var seen = Set<String>()
                for row in rows {
                    let input = row.input.rawValue
                    let output = row.output.rawValue
                    guard isLetter(input), isLetter(output) else {
                        throw MinecraftExportError.unsupported(layer, input, output)
                    }
                    guard seen.insert(input).inserted else {
                        throw MinecraftExportError.duplicate(layer, input)
                    }
                    text += "\(mode.rawValue)\t\(modifier.rawValue)\t\(input)\t\(output)\n"
                }
            }
        }
        return Data(text.utf8)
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
