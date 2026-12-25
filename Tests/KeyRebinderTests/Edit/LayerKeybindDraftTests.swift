import Foundation
import Testing
@testable import KeyRebinder

struct LayerKeybindDraftTests {
    @Test func minecraftExportRejectsDuplicateInputsInImportedLayer() throws {
        let row = #"{"layer":{"mode":"menus","modifier":"shift"},"input":"a","output":"b"}"#
        let json = #"{"bindings":[\#(row),\#(row)]}"#
        let draft = try JSONDecoder().decode(LayerKeybindDraft.self, from: Data(json.utf8))
        #expect(throws: (any Error).self) { try draft.minecraftLayout() }
    }

    @Test func eachOfSixLayersKeepsItsOwnOutput() throws {
        let layers = KeybindLayer.Mode.allCases.flatMap { mode in
            KeybindLayer.Modifier.allCases.map { KeybindLayer(mode: mode, modifier: $0) }
        }
        let outputs = ["a", "b", "c", "d", "e", "f"].map(KarabinerEvent.key)
        #expect(layers.count == 6)
        var draft = LayerKeybindDraft.defaultValue
        for (layer, output) in zip(layers, outputs) {
            draft.set(output, for: .key("q"), in: layer)
        }
        let saved = try JSONDecoder().decode(LayerKeybindDraft.self, from: JSONEncoder().encode(draft))
        for (layer, output) in zip(layers, outputs) {
            #expect(saved.resolve(.key("q"), in: layer) == .init(key: output, source: layer))
            #expect(saved.resolve(.key("w"), in: layer) == .init(key: .key("w"), source: nil))
        }
    }

    @Test func originalBlocksInheritanceUntilCleared() {
        var draft = LayerKeybindDraft.defaultValue
        let input = KarabinerEvent.key("q")
        let normal = KeybindLayer(mode: .menus)
        let shift = KeybindLayer(mode: .menus, modifier: .shift)
        let option = KeybindLayer(mode: .menus, modifier: .option)
        draft.set(.key("e"), for: input, in: normal)
        #expect(draft.resolve(input, in: .init(modifier: .shift)) == .init(key: input, source: nil))
        draft.set(input, for: input, in: shift)
        #expect(draft.resolve(input, in: shift) == .init(key: input, source: shift))
        #expect(draft.resolve(input, in: option) == .init(key: .key("e"), source: normal))
        draft.set(nil, for: input, in: shift)
        #expect(draft.resolve(input, in: shift) == .init(key: .key("e"), source: normal))
        draft.set(nil, for: input, in: normal)
        #expect(draft.resolve(input, in: normal) == .init(key: input, source: nil))
        #expect(draft == .defaultValue)
    }

    @Test func invalidEditsLeaveTheLastValidOutputAlone() {
        var draft = LayerKeybindDraft.defaultValue
        let layer = KeybindLayer()
        draft.set(.key("f3"), for: .key("q"), in: layer)
        let before = draft
        let invalid: [KarabinerEvent] = [.pointing("button1"), .key("left_shift"), .consumer("mute"),
                                         .key("vk_none"), .other(.array([])), .key("unknown")]
        for event in invalid {
            draft.set(event, for: .key("q"), in: layer)
            draft.set(.key("q"), for: event, in: layer)
        }
        #expect(draft == before)
    }

    @Test func importedDraftRejectsUnsupportedOutputs() throws {
        func decode(_ output: String) throws -> LayerKeybindDraft {
            let json = #"{"bindings":[{"layer":{"mode":"game","modifier":"normal"},"input":"e","output":"\#(output)"}]}"#
            return try JSONDecoder().decode(LayerKeybindDraft.self, from: Data(json.utf8))
        }
        #expect(try decode("f3") != .defaultValue)
        for code in ["left_shift", "right_option", "fn", "button1", "vk_none", "not_a_key", "a+b"] {
            #expect(throws: DecodingError.self) { try decode(code) }
        }
    }
}
