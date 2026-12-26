import AppKit
import STDesign
import STPlatform
import SwiftUI

struct ProcessControlPage: View {
    @Environment(\.stTheme) private var theme
    @Environment(\.stWindowIsVisible) private var visible
    @State private var snapshot: ProcessControlSampler.Snapshot?

    @State private var warnings: [SessionAppInstance: String] = [:]
    @State private var pendingQuit: SessionAppInstance?
    let model: AppModel

    init(model: AppModel, initial: ProcessControlSampler.Snapshot? = nil) {
        self.model = model
        _snapshot = State(initialValue: initial)
    }

    var body: some View {
        PageContainer {
            STPageHeader(title: "Process Control", tagline: "Manage tools for Minecraft and check Mac usage.") { EmptyView() }
            VStack(alignment: .leading, spacing: 14) {
                ForEach(warnings.keys.sorted { $0.pid < $1.pid }, id: \.self) { instance in
                    if let name = warnings[instance] {
                        HStack {
                            Text("\(name) has sustained high usage.").stStyle(.body)
                            Spacer()
                            Button("Quit App…") { pendingQuit = instance }
                        }
                    }
                }
                sessionTools
                Divider()
                ProcessAppControls(model: model)
                Divider()
                PageSectionTitle("This Mac")
                metric("CPU", percent(snapshot?.cpuFraction))
                metric("Memory used", bytes(snapshot?.memory?.used))
                metric("Available memory", bytes(snapshot?.memory?.available))
                metric("GPU", "Unavailable")
                note("Available memory includes free and inactive pages. Both memory figures are estimates.")
                Divider()
                PageSectionTitle("Running apps")
                note("CPU uses one core as 100%. Memory shows each app’s footprint without helpers.")
                HStack {
                    Text("App")
                    Spacer()
                    columns("CPU", "Memory")
                }
                .stStyle(.caption)
                .foregroundStyle(theme.inkSecondary)
                if let snapshot {
                    if snapshot.apps.isEmpty { note("No running apps to show.") }
                    ForEach(snapshot.apps) { app in
                        HStack {
                            Text(app.name).lineLimit(1).help(app.name)
                            Spacer(minLength: 4)
                            columns(percent(app.coreFraction), bytes(app.bytes))
                        }
                        .stStyle(.body)
                        .foregroundStyle(STColor.ink)
                        .accessibilityElement(children: .combine)
                    }
                } else {
                    note("Reading app usage…")
                }
            }
            .padding(.top, 22)
        }
        .confirmationDialog("Quit " + (pendingQuit.flatMap { warnings[$0] } ?? "app") + "?",
                            isPresented: Binding(get: { pendingQuit != nil }, set: { if !$0 { pendingQuit = nil } }),
                            titleVisibility: .visible, presenting: pendingQuit) { instance in
            Button("Quit App", role: .destructive) {
                guard let name = warnings[instance] else { return }
                model.lastProcessResult = model.sessionWorkspace.quit(instance)
                    ? "Asked \(name) to quit." : "Couldn’t quit \(name)."
            }
            Button("Cancel", role: .cancel) {}
        }
        .task(id: WatchKey(visible: visible, rules: model.processRules.apps ?? [])) {
            warnings = [:]
            pendingQuit = nil
            var history = ProcessWarnings()
            guard visible else { return }
            snapshot = nil
            let sampler = ProcessControlSampler()
            while !Task.isCancelled {
                var monitored: [Int32: (SessionAppRule, SessionAppInstance)] = [:]
                var names: [Int32: String] = [:]
                for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isTerminated {
                    if let rule = model.processRules.apps?.first(where: { $0.id == app.bundleIdentifier }),
                       let instance = MacSessionWorkspace.identify(app) {
                        monitored[instance.pid] = (rule, instance)
                    }
                    names[app.processIdentifier] = app.localizedName ?? "App \(app.processIdentifier)"
                }
                let next = await sampler.sample(names)
                guard !Task.isCancelled else { return }
                let high = Set(next.apps.compactMap { app -> SessionAppInstance? in
                    guard let (rule, instance) = monitored[app.id],
                          rule.exceeds(cpu: app.coreFraction, bytes: app.bytes) else { return nil }
                    return instance
                })
                let active = history.update(high)
                warnings = Dictionary(uniqueKeysWithValues: active.map { ($0, names[$0.pid] ?? $0.bundle) })
                if let pendingQuit, !active.contains(pendingQuit) { self.pendingQuit = nil }
                snapshot = next
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    private struct WatchKey: Equatable {
        let visible: Bool
        let rules: [SessionAppRule]
    }

    private var sessionTools: some View {
        VStack(alignment: .leading, spacing: 12) {
            PageSectionTitle("When Minecraft starts")
            note("After the last game quits, sTools restores the switches it changed. Your manual changes take priority.")
            ForEach(ToolID.allCases.filter(\.hasSwitch)) { tool in
                HStack {
                    Text(tool.title).stStyle(.body).foregroundStyle(STColor.ink)
                    Spacer()
                    Picker(tool.title, selection: Binding(
                        get: { model.processRules[tool] },
                        set: { model.changeProcessRule(tool, to: $0) }
                    )) {
                        ForEach(ProcessControlRules.Action.allCases, id: \.self) { action in
                            Text(action.rawValue).tag(action)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .frame(width: 134)
                }
            }
            note("Turning on the timer or recorder only arms it. Active countdowns and recordings stay on.")
            if !model.accessibilityGranted {
                note("Allow Accessibility to detect Minecraft sessions.")
            }
            if let result = model.lastProcessResult { note(result) }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(theme.accent)
        }
        .stStyle(.body)
        .foregroundStyle(STColor.ink)
        .accessibilityElement(children: .combine)
    }

    private func columns(_ cpu: String, _ memory: String) -> some View {
        HStack(spacing: 12) {
            Text(cpu).frame(width: 82, alignment: .trailing)
            Text(memory).frame(width: 100, alignment: .trailing)
        }
        .monospacedDigit()
    }

    private func note(_ text: String) -> some View {
        Text(text).stStyle(.caption).foregroundStyle(theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
    }

    private func percent(_ value: Double?) -> String {
        value?.formatted(.percent.precision(.fractionLength(1))) ?? "—"
    }

    private func bytes(_ value: UInt64?) -> String {
        value.map { ByteCountFormatter.string(fromByteCount: Int64(clamping: $0), countStyle: .memory) } ?? "—"
    }
}
