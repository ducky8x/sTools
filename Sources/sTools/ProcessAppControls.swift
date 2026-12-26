import AppKit
import STDesign
import SwiftUI
import UniformTypeIdentifiers

struct ProcessAppControls: View {
    let model: AppModel
    @State private var issue: String?
    @Environment(\.stTheme) private var theme
    private var rules: [SessionAppRule] { model.processRules.apps ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                PageSectionTitle("Apps")
                Spacer()
                Button("Add App…", action: choose)
            }
            Text("Open apps with Minecraft or watch their usage here. Only copies opened by sTools can close automatically.")
                .stStyle(.caption).foregroundStyle(theme.inkSecondary)
            if let issue { Text(issue).stStyle(.caption).foregroundStyle(STColor.danger) }
            ForEach(rules) { app in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(app.name).stStyle(.body).lineLimit(1).help(app.id)
                        Spacer()
                        Button("Remove") { model.editSessionApps(rules.filter { $0.id != app.id }) }
                            .accessibilityLabel("Remove \(app.name)")
                    }
                    Toggle("Open when Minecraft starts", isOn: binding(app, \.openOnStart))
                    if app.openOnStart {
                        Toggle("Close after the last game quits", isOn: binding(app, \.closeOnExit))
                    }
                    limit("CPU warning", app, \.cpuLimit, [25, 50, 75, 100, 150, 200, 400], "%")
                    limit("Memory warning", app, \.memoryLimit, [1, 2, 4, 8, 16, 32], " GB")
                }
                .padding(12)
                .background(STColor.raised, in: RoundedRectangle(cornerRadius: 10))
            }
            if !rules.isEmpty {
                Text("Warnings appear on this page after three consecutive high readings. They never close an app automatically.")
                    .stStyle(.caption).foregroundStyle(theme.inkSecondary)
            }
        }
    }

    private func limit(_ title: String, _ app: SessionAppRule, _ key: WritableKeyPath<SessionAppRule, Int?>,
                       _ choices: [Int], _ unit: String) -> some View {
        HStack {
            Text(title).stStyle(.caption)
            Spacer()
            Picker(title, selection: binding(app, key)) {
                Text("Off").tag(Int?.none)
                ForEach(choices, id: \.self) { value in Text("\(value)\(unit)").tag(Optional(value)) }
            }
            .labelsHidden().pickerStyle(.menu).frame(width: 112)
        }
    }

    private func binding<T>(_ app: SessionAppRule, _ key: WritableKeyPath<SessionAppRule, T>) -> Binding<T> {
        Binding(get: { (rules.first { $0.id == app.id } ?? app)[keyPath: key] }, set: { value in
            var next = rules
            guard let index = next.firstIndex(where: { $0.id == app.id }) else { return }
            next[index][keyPath: key] = value
            if !next[index].openOnStart { next[index].closeOnExit = false }
            model.editSessionApps(next)
        })
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Add App"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let app = MacSessionWorkspace.choice(url) else {
            issue = "Choose a regular app other than Minecraft or sTools."
            return
        }
        guard !rules.contains(where: { $0.id == app.id }) else {
            issue = "\(app.name) is already on this list."
            return
        }
        issue = nil
        model.editSessionApps(rules + [app])
    }
}
