import AppKit
import STDesign
import STPlatform
import SwiftUI
import UniformTypeIdentifiers

/// Settings (spec 6.2): General, Appearance, Updates, Data, Help.
struct SettingsPage: View {
    let model: AppModel
    @State private var generalAdvancedIsOpen: Bool
    @State private var appearanceAdvancedIsOpen = false
    @State private var dataMessage: String?
    @State private var isResetConfirming = false
    @State private var isResetAllToolsConfirming = false
    @State private var diagnosticsCopied = false

    init(model: AppModel, generalAdvancedIsOpen: Bool = false) {
        self.model = model
        _generalAdvancedIsOpen = State(initialValue: generalAdvancedIsOpen)
    }

    var body: some View {
        PageContainer {
            STPageHeader(title: "Settings", tagline: "How sTools looks, sounds and moves.") { EmptyView() }

            PageSectionTitle("General").padding(.top, 28).padding(.bottom, 4)
            STSettingsRow("Open at login", showsRule: false) {
                HStack(spacing: 10) {
                    if model.loginItemState == .requiresApproval {
                        Button("Open System Settings\u{2026}") { model.loginItem.openSystemSettings() }
                            .buttonStyle(STButtonStyle(.quiet))
                    }
                    STSwitch(isOn: Binding(get: { model.loginItem.isEnabled }, set: { model.setOpensAtLogin($0) }), label: "Open at login")
                }
            }
            STAdvancedDisclosure(isExpanded: $generalAdvancedIsOpen) {
                STSettingsRow("Restore tools that were on at quit", showsRule: false) {
                    STSwitch(isOn: model.generalBinding(\.restoreToolsAtQuit), label: "Restore tools that were on at quit")
                }
            }
            .padding(.top, 14)

            PageSectionTitle("Appearance").padding(.top, 28).padding(.bottom, 4)
            STSettingsRow("Sounds") {
                STSwitch(isOn: model.appearanceBinding(\.soundsEnabled), label: "Sounds")
            }
            STSettingsRow("Volume") {
                STSlider(value: model.percentBinding(\.soundVolume), in: 0...100, step: 5, label: "Volume",
                         valueText: PercentFormat.text, parse: PercentFormat.parse)
                    .frame(width: 260)
            }
            STSettingsRow("Reduce animations", showsRule: false) {
                STSwitch(isOn: model.appearanceBinding(\.reducesAnimations), label: "Reduce animations")
            }
            Text(Self.reduceAnimationsNote(systemReducesMotion: model.theme.systemReduceMotion))
                .stStyle(.caption)
                .foregroundStyle(model.theme.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            STAdvancedDisclosure(isExpanded: $appearanceAdvancedIsOpen) {
                appearanceAdvancedRows
            }
            .padding(.top, 14)

            UpdatesSection(model: model)

            PageSectionTitle("Data").padding(.top, 28).padding(.bottom, 4)
            STSettingsRow("Settings file") {
                HStack(spacing: 14) {
                    Button("Export settings\u{2026}") { exportSettings() }
                        .buttonStyle(STButtonStyle(.secondary))
                    Button("Import settings\u{2026}") { importSettings() }
                        .buttonStyle(STButtonStyle(.secondary))
                }
            }
            Text("Process Control rules stay on this Mac and aren’t included in settings files.")
                .stStyle(.caption).foregroundStyle(STColor.inkSecondary)
            if let dataMessage {
                Text(dataMessage).stStyle(.caption).foregroundStyle(STColor.inkSecondary).padding(.top, 4)
            }
            STSettingsRow("Reset all tools to default") {
                Button("Reset All Tools\u{2026}") { isResetAllToolsConfirming = true }
                    .buttonStyle(STButtonStyle(.secondary))
            }
            .confirmationDialog(
                "Reset every tool\u{2019}s settings to default?", isPresented: $isResetAllToolsConfirming, titleVisibility: .visible,
                actions: {
                    Button("Reset All Tools", role: .destructive) { model.resetAllToolsToDefault() }
                    Button("Cancel", role: .cancel) {}
                },
                message: { Text(AppModel.resetAllToolsMessage) })
            STSettingsRow("Reset sTools", showsRule: false) {
                Button("Reset sTools\u{2026}") { isResetConfirming = true }
                    .buttonStyle(STButtonStyle(.secondary))
            }
            .confirmationDialog(
                "Reset sTools?", isPresented: $isResetConfirming, titleVisibility: .visible,
                actions: {
                    Button("Reset sTools", role: .destructive) { resetApp() }
                    Button("Cancel", role: .cancel) {}
                },
                message: { Text("This clears every setting and brings back the first-launch introduction. Your current settings are backed up first, then sTools opens again.") })

            PageSectionTitle("Help").padding(.top, 28).padding(.bottom, 4)
            STSettingsRow("Replay Introduction") {
                Button("Replay Introduction") { model.replayIntroduction() }
                    .buttonStyle(STButtonStyle(.secondary))
            }
            STSettingsRow("Copy Diagnostics", showsRule: false) {
                HStack(spacing: 10) {
                    if diagnosticsCopied {
                        Text("Copied").stStyle(.caption).foregroundStyle(STColor.inkSecondary)
                    }
                    Button("Copy Diagnostics") { copyDiagnostics() }
                        .buttonStyle(STButtonStyle(.secondary))
                }
            }
        }
    }

    /// The line under Reduce animations: macOS's Reduce motion turns it on too, whatever the switch says.
    static func reduceAnimationsNote(systemReducesMotion: Bool) -> String {
        systemReducesMotion
            ? "Animations are off for now: Reduce motion is on in macOS\u{2019}s Accessibility settings."
            : "Turns off every animation. macOS\u{2019}s Reduce motion (Accessibility settings) turns them off too."
    }

    @ViewBuilder private var appearanceAdvancedRows: some View {
        STSettingsRow("Text size") {
            STSlider(value: model.percentBinding(\.textScale), in: 90...130, step: 5, label: "Text size",
                     valueText: PercentFormat.text, parse: PercentFormat.parse)
                .frame(width: 260)
        }
        STSettingsRow("Accent color") {
            STColorWell(hex: model.appearanceBinding(\.accentHex), label: "Accent color")
        }
    }

    // MARK: - Actions

    private func exportSettings() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "sTools"
        panel.allowedContentTypes = [Self.settingsFileType]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let summary = try await model.exportSettings(to: url)
                dataMessage = Self.exportedMessage(groups: summary.documentNames.count)
            } catch {
                dataMessage = "Couldn\u{2019}t export: \(error.localizedDescription)"
            }
        }
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.settingsFileType]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do {
                let report = try await model.importSettings(from: url)
                dataMessage = Self.importedMessage(applied: report.appliedCount, skipped: report.skippedCount)
            } catch {
                dataMessage = "Couldn\u{2019}t import: \(error.localizedDescription)"
            }
        }
    }

    /// "Exported 7 setting groups."
    static func exportedMessage(groups: Int) -> String {
        "Exported \(CountText.of(groups, "setting group"))."
    }

    /// "Imported 5 items.", or "Imported 4 items, skipped 2." when some were skipped.
    static func importedMessage(applied: Int, skipped: Int) -> String {
        "Imported \(CountText.of(applied, "item"))" + (skipped > 0 ? ", skipped \(skipped)." : ".")
    }

    /// Relaunches so that no setting still held in memory is written back (spec 6.2: re-runs the Prologue).
    private func resetApp() {
        Task {
            do {
                try await model.resetAppSettings()
                model.settingsWereReset = true
                AppRelauncher.relaunch()
            } catch {
                dataMessage = error.localizedDescription
            }
        }
    }

    private func copyDiagnostics() {
        model.copyDiagnostics()
        diagnosticsCopied = true
    }

    private static let settingsFileType = UTType(filenameExtension: "stools-settings") ?? .json
}
