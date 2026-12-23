import AppKit
import STDesign
import SwiftUI
import UniformTypeIdentifiers

/// App and import selection are transient. The page header still switches the global profile.
struct FocusedLayoutPane: View {
    let controller: KeyRebinderController
    let keyboard: KeyboardLayout
    @State var target: FocusedTarget?
    @State var source: String
    @Environment(\.stTheme) private var theme

    var body: some View {
        let preview = FocusedPreview(controller: controller, target: target, source: source)
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(preview.status).stStyle(.label).foregroundStyle(theme.accent).accessibilityAddTraits(.isHeader)
                Text("Focus changes haven\u{2019}t been verified. This preview doesn\u{2019}t change your keys or switch profiles.")
                    .stStyle(.body).foregroundStyle(STColor.ink)
                Text("Global profile: \(controller.currentProfile ?? "Unavailable"). The profile menu above changes it everywhere.")
                    .stStyle(.caption).foregroundStyle(theme.inkSecondary)
                targetMenu
                Text(preview.scope).stStyle(.body).foregroundStyle(STColor.ink)
                if case .application(_, let id) = target, !id.isEmpty {
                    Text(id).stStyle(.caption).foregroundStyle(theme.inkSecondary)
                }
                sourceMenu
                ForEach(preview.issues.indices, id: \.self) { index in
                    Text(preview.issues[index]).stStyle(.caption).foregroundStyle(theme.inkSecondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 640, alignment: .leading)
            KeyboardPlate(controller: controller, layout: keyboard, showsHotkeys: false, preview: preview)
        }
    }

    private var targetMenu: some View {
        Menu {
            Button("Choose an App\u{2026}") { chooseApplication() }
            Button("Minecraft (unavailable)") { target = .minecraft }
        } label: {
            STMenuLabel("Preview for app")
        }
        .stMenuStyle()
        .accessibilityLabel("Choose an app for preview")
    }

    private var sourceMenu: some View {
        let names = controller.config?.profiles.map(\.name) ?? []
        return Menu {
            ForEach(names.indices, id: \.self) { index in
                Button(names[index]) { source = names[index] }
            }
        } label: {
            STMenuLabel(source.isEmpty ? "Choose a layout" : "Layout: \(source)", widest: 220)
        }
        .stMenuStyle()
        .disabled(names.isEmpty)
        .accessibilityLabel("Preview layout from profile: \(source)")
    }

    private func chooseApplication() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        target = .application(name: url.deletingPathExtension().lastPathComponent, bundleID: Bundle(url: url)?.bundleIdentifier ?? "")
    }
}
