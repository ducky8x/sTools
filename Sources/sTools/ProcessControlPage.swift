import AppKit
import STDesign
import STPlatform
import SwiftUI

struct ProcessControlPage: View {
    @Environment(\.stTheme) private var theme
    @Environment(\.stWindowIsVisible) private var visible
    @State private var order = RunningAppOrder()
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
                                .buttonStyle(STButtonStyle(.secondary))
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
                note("CPU uses one core as 100%. Memory shows only each app’s main process. The Mac total also includes helpers, background services and macOS.")
                HStack(spacing: 12) {
                    sortButton(.app)
                    Spacer(minLength: 0)
                    sortButton(.cpu).frame(width: 82, alignment: .trailing)
                    sortButton(.memory).frame(width: 100, alignment: .trailing)
                }
                if let snapshot {
                    if snapshot.apps.isEmpty { note("No running apps to show.") }
                    ForEach(order.sorted(snapshot.apps)) { app in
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
            VStack(spacing: 0) {
                ForEach(ToolID.allCases.filter(\.hasSwitch)) { tool in
                    STChoiceRow(tool.title) {
                        STSegmented(selection: Binding(
                            get: { model.processRules[tool] },
                            set: { model.changeProcessRule(tool, to: $0) }
                        ), options: ProcessControlRules.Action.allCases.map { STSegmentedOption($0, $0.rawValue) })
                    }
                }
            }
            note("“Turn on” starts the countdown or recording. Both keep running when Minecraft quits.")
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

    private func sortButton(_ column: RunningAppOrder.Column) -> some View {
        let active = order.column == column
        let arrow = order.ascending ? "chevron.up" : "chevron.down"
        return Button {
            order.select(column)
        } label: {
            HStack(spacing: 5) {
                Text(column.rawValue).stStyle(.caption)
                Image(systemName: active ? arrow : "chevron.up.chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(active ? theme.accent : theme.inkSecondary)
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Sort by \(column.rawValue)")
        .accessibilityValue(active ? (order.ascending ? "Ascending" : "Descending") : "Unsorted")
        .help(active ? "Reverse sort order" : "Sort by \(column.rawValue)")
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

struct RunningAppOrder {
    enum Column: String {
        case app = "App", cpu = "CPU", memory = "Memory"
    }

    private(set) var column = Column.app
    private(set) var ascending = true

    mutating func select(_ next: Column) {
        ascending = next == column ? !ascending : next == .app
        column = next
    }

    func sorted(_ apps: [ProcessControlSampler.App]) -> [ProcessControlSampler.App] {
        apps.sorted { lhs, rhs in
            switch column {
            case .app: break
            case .cpu:
                if let first = precedes(lhs.coreFraction, rhs.coreFraction) { return first }
            case .memory:
                if let first = precedes(lhs.bytes, rhs.bytes) { return first }
            }
            let name = lhs.name.localizedStandardCompare(rhs.name)
            if name == .orderedSame { return lhs.id < rhs.id }
            return name == (column == .app && !ascending ? .orderedDescending : .orderedAscending)
        }
    }

    // Missing readings stay last in both directions. Ties fall through to name and PID.
    private func precedes<T: Comparable>(_ lhs: T?, _ rhs: T?) -> Bool? {
        guard lhs != rhs else { return nil }
        guard let lhs, let rhs else { return lhs != nil }
        return ascending ? lhs < rhs : lhs > rhs
    }
}
