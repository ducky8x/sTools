import AppKit
import STDesign
import SwiftUI
import UniformTypeIdentifiers

struct LayerKeybindPane: View {
    @Bindable var editor: LayerKeybindEditor
    let close: () -> Void
    @Environment(\.stTheme) private var theme
    @State private var boardWidth: CGFloat = 0
    @State private var showsPicker = false
    @State private var exportError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Layer keybinds").stStyle(.sectionTitle).foregroundStyle(STColor.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done", action: close).buttonStyle(STButtonStyle(.secondary))
                        .accessibilityLabel("Close layer keybinds")
                }
                Text("Draft · Not active").stStyle(.label).foregroundStyle(theme.accent)
                Text("Select a key to preview its output. Changes save automatically and don\u{2019}t affect typing.")
                    .stStyle(.body).foregroundStyle(theme.inkSecondary)
                if let profile = editor.profile {
                    Text("Starting mappings: \(profile), using the device scope selected in Key Rebinder.")
                        .stStyle(.caption).foregroundStyle(theme.inkSecondary)
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            VStack(spacing: 0) {
                STChoiceRow("Mode") {
                    STSegmented(selection: $editor.layer.mode, options: KeybindLayer.Mode.allCases.map {
                        STSegmentedOption($0, $0.title)
                    })
                }
                STChoiceRow("Held modifier", showsRule: false) {
                    STSegmented(selection: $editor.layer.modifier, options: KeybindLayer.Modifier.allCases.map {
                        STSegmentedOption($0, $0.title)
                    })
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            STPlate {
                VStack(alignment: .leading, spacing: 10) {
                    board
                    Text(legend)
                        .stStyle(.caption).foregroundStyle(theme.inkSecondary)
                    Text("Single keyboard keys only. No modifiers or mouse buttons.")
                        .stStyle(.caption).foregroundStyle(theme.inkSecondary)
                }
                .padding(16)
            }
            if let key = editor.selectedKey {
                inspector(for: key).frame(maxWidth: 640, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 8) {
                Button("Export Minecraft Layout…", action: exportMinecraftLayout)
                    .buttonStyle(STButtonStyle(.secondary))
                    .accessibilityHint("Choose where to save overrides from all six layers.")
                Text("The experimental Minecraft prototype accepts only letters a–z. Exporting doesn’t activate this draft system-wide. If Karabiner is active, Minecraft receives its output instead of the physical key.")
                    .stStyle(.body).foregroundStyle(theme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: 640, alignment: .leading)
            .alert("Couldn’t export Minecraft layout", isPresented: Binding(
                get: { exportError != nil }, set: { if !$0 { exportError = nil } }
            )) {
                Button("OK") { exportError = nil }
            } message: {
                Text(exportError ?? "")
            }
        }
    }

    private func exportMinecraftLayout() {
        do {
            try editor.exportMinecraftLayout { name in
                let panel = NSSavePanel()
                panel.nameFieldStringValue = name
                panel.allowedContentTypes = [.tabSeparatedText]
                return panel.runModal() == .OK ? panel.url : nil
            }
        } catch {
            exportError = error.localizedDescription
        }
    }

    private var geometry: BoardGeometry { BoardGeometry(keyboardOnly: editor.keyboard, width: boardWidth) }
    private var scrolls: Bool { geometry.size.width > boardWidth + 0.5 }

    private var legend: String {
        let colors = "Gold shows outputs set here. Gray shows inherited outputs."
        return scrolls ? "Scroll sideways for more keys. " + colors : colors
    }

    private var board: some View {
        ScrollView(.horizontal) {
            KeyboardBoard(layout: editor.keyboard, geometry: geometry, state: editor.cap,
                          arcTarget: { _ in nil }, describe: { editor.description(of: $0.event) },
                          onSelect: editor.select)
                .padding(.bottom, scrolls ? 12 : 0)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollIndicators(scrolls ? .visible : .hidden)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: geometry.size.height + (scrolls ? 12 : 0))
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { boardWidth = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Keyboard, editing \(editor.layer.title)")
    }

    private func inspector(for key: KarabinerEvent) -> some View {
        let output = editor.output(for: key)
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            Text(output.key.map { "\(KeyNames.name(for: key)) → \(KeyNames.name(for: $0))" } ?? KeyNames.name(for: key))
                .stStyle(.sectionTitle).foregroundStyle(STColor.ink)
                .accessibilityLabel(editor.description(of: key))
            if LayerKeybindDraft.supports(key) {
                Text(editor.source(for: key)).stStyle(.body).foregroundStyle(theme.inkSecondary)
                    .accessibilityHidden(true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { actions(for: key) }.fixedSize()
                    VStack(alignment: .leading, spacing: 10) { actions(for: key) }
                }
            } else {
                Text("This key can\u{2019}t be edited.").stStyle(.body).foregroundStyle(theme.inkSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(STColor.surface, in: shape)
        .overlay { shape.strokeBorder(STColor.rule, lineWidth: 1) }
    }

    @ViewBuilder private func actions(for key: KarabinerEvent) -> some View {
        Button("Choose\u{2026}") { showsPicker = true }
            .buttonStyle(STButtonStyle(.secondary))
            .accessibilityLabel("Choose output for \(KeyNames.name(for: key))")
            .popover(isPresented: $showsPicker) {
                KeyPicker(includes: LayerKeybindDraft.supports) { output in
                    editor.setOutput(output)
                    showsPicker = false
                }
                .stMotionRoot(theme)
            }
        Button("Original key") { editor.setOutput(key) }
            .buttonStyle(STButtonStyle(.secondary))
            .help("Use the physical key instead of an inherited mapping.")
        Button(editor.layer.modifier == .normal ? "Reset to inherited" : "Inherit Normal") { editor.setOutput(nil) }
            .buttonStyle(STButtonStyle(.quiet))
            .disabled(editor.output(for: key).source != editor.layer)
    }
}
