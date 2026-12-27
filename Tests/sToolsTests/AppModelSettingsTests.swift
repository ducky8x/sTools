import Crosshair
import Foundation
import STPlatform
import Testing
@testable import sTools

@MainActor
@Suite("AppModel settings")
struct AppModelSettingsTests {
    @Test func importsLayerKeybindDraft() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "draft.stools-settings")
        let file = #"{"format":1,"app":"sTools","documents":{"layerKeybindDraft":{"version":1,"value":{"bindings":[]}}},"images":{}}"#
        try Data(file.utf8).write(to: url)
        let report = try await SettingsBackup(directory: directory).importSettings(
            from: url, knownVersions: AppModel.knownSettingsVersions)
        #expect(report.documents == [.init(name: "layerKeybindDraft", outcome: .applied)])
    }

    @Test func generalBindingPersists() async {
        let harness = Harness(accessibility: .granted)
        harness.model.generalBinding(\.restoreToolsAtQuit).wrappedValue = true
        await harness.model.settings.flush()
        #expect(SettingsStore(directory: harness.directory).load(GeneralSettings.self).restoreToolsAtQuit)
    }

    @Test func updatesBindingPersists() async {
        let harness = Harness(accessibility: .granted)
        harness.model.updatesBinding(\.checksAutomatically).wrappedValue = false
        await harness.model.settings.flush()
        #expect(SettingsStore(directory: harness.directory).load(UpdateSettings.self).checksAutomatically == false)
    }

    @Test func settingOpensAtLoginCallsTheLoginItem() {
        let harness = Harness(accessibility: .granted)
        guard let fake = harness.model.loginItem as? FakeLoginItem else {
            Issue.record("expected FakeLoginItem")
            return
        }
        harness.model.setOpensAtLogin(true)
        #expect(fake.state == .enabled)
        #expect(harness.model.loginItemState == .enabled)
    }

    @Test func shutDownRecordsOnToolsWhenRestoreIsEnabled() async {
        let harness = Harness(accessibility: .granted, usesRealControllers: true)
        harness.model.generalBinding(\.restoreToolsAtQuit).wrappedValue = true
        harness.model.setTool(.crosshair, on: true)
        await harness.model.shutDown()
        #expect(harness.model.general.toolsOnAtQuit == [ToolID.crosshair.rawValue])
        #expect(!harness.model.isOn(.crosshair), "shutDown still turns every tool off")
    }

    @Test func shutDownDoesNotRecordWhenRestoreIsDisabled() async {
        let harness = Harness(accessibility: .granted, usesRealControllers: true)
        harness.model.setTool(.crosshair, on: true)
        await harness.model.shutDown()
        #expect(harness.model.general.toolsOnAtQuit.isEmpty)
    }

    @Test func restoreToolsIfNeededTurnsBackOnWhatWasRecorded() {
        let harness = Harness(accessibility: .granted, usesRealControllers: true)
        harness.model.generalBinding(\.restoreToolsAtQuit).wrappedValue = true
        harness.model.general.toolsOnAtQuit = [ToolID.crosshair.rawValue]
        harness.model.restoreToolsIfNeeded()
        #expect(harness.model.isOn(.crosshair))
    }

    @Test func restoreToolsIfNeededDoesNothingWhenDisabled() {
        let harness = Harness(accessibility: .granted, usesRealControllers: true)
        harness.model.general.toolsOnAtQuit = [ToolID.crosshair.rawValue]
        harness.model.restoreToolsIfNeeded()
        #expect(!harness.model.isOn(.crosshair))
    }

    @Test func importHotkeysNarrowsScopeBeforeTheNextEdit() async throws {
        let timer = HotkeyBinding(combo: HotkeyCombo(keyCode: 105, modifiers: []), actions: [.startTimer],
                                  scopeOverride: .minecraftOnly)
        let crosshair = HotkeyBinding(combo: HotkeyCombo(keyCode: 18, modifiers: .command), actions: [.toggle(.crosshair)])
        let imported = HotkeySettings(isEnabled: true, bindings: [timer, crosshair])
        let registrar = FakeHotkeyRegistrar()
        let harness = Harness(accessibility: .denied, hotkeyRegistrar: registrar, hotkeys: imported)
        let center = harness.model.hotkeys
        center.setFrontApp(.other)
        let file = harness.directory.appending(path: "hotkeys.stools-settings")
        try await harness.model.exportSettings(to: file)

        center.update(timer.id, scope: .set(.everywhere))
        center.alsoFiresWithShiftOrControl = true
        try #require(registrar.registered[timer.id] == timer.combo)
        try #require(registrar.registered.values.contains(HotkeyCombo(keyCode: timer.combo.keyCode, modifiers: .shift)))

        let report = try await harness.model.importSettings(from: file)
        #expect(report.documents.contains(.init(name: HotkeySettings.name, outcome: .applied)))
        #expect(SettingsStore(directory: harness.directory).load(HotkeySettings.self) == imported)
        #expect(registrar.registered.isEmpty)
        #expect(!center.alsoFiresWithShiftOrControl)
        #expect(center.bindings == [timer, crosshair])
        let reloaded = try #require(center.bindings.first { $0.id == timer.id })
        #expect(center.effectiveScope(for: reloaded) == .minecraftOnly)

        center.update(crosshair.id, scope: .set(.everywhere))
        #expect(registrar.registered == [crosshair.id: crosshair.combo])
        await harness.store.flush()
        var edited = imported
        edited.bindings[1].scopeOverride = .everywhere
        #expect(SettingsStore(directory: harness.directory).load(HotkeySettings.self) == edited)
        center.setFrontApp(.minecraft)
        #expect(registrar.registered == [timer.id: timer.combo, crosshair.id: crosshair.combo])
    }

    @Test func importHotkeysLeavesRegistrationsAloneOnFailureOrCancellation() async throws {
        let registrar = FakeHotkeyRegistrar()
        let harness = Harness(accessibility: .denied, hotkeyRegistrar: registrar)
        let file = harness.directory.appending(path: "disabled.stools-settings")
        try await harness.model.exportSettings(to: file)
        let center = harness.model.hotkeys
        center.isEnabled = true
        center.alsoFiresWithShiftOrControl = true
        center.add(combo: HotkeyCombo(keyCode: 105, modifiers: []), actions: [.startTimer], scopeOverride: .everywhere)
        await harness.store.flush()
        let before = center.settings
        let registrations = registrar.registered
        try #require(!registrations.isEmpty)

        let task = Task { @MainActor in try await harness.model.importSettings(from: file) }
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("A canceled import applied settings")
        } catch is CancellationError {}
        #expect(center.settings == before)
        #expect(registrar.registered == registrations)
        #expect(SettingsStore(directory: harness.directory).load(HotkeySettings.self) == before)

        try Data("{}".utf8).write(to: file)
        do {
            try await harness.model.importSettings(from: file)
            Issue.record("An invalid backup was accepted")
        } catch SettingsBackupError.notABackup {}
        #expect(center.settings == before)
        #expect(registrar.registered == registrations)
    }

    @Test func exportThenImportRoundTripsASetting() async throws {
        let harness = Harness(accessibility: .granted)
        harness.model.appearanceBinding(\.soundVolume).wrappedValue = 0.42
        let file = FileManager.default.temporaryDirectory.appending(path: "export-\(UUID().uuidString).stools-settings")
        defer { try? FileManager.default.removeItem(at: file) }

        let summary = try await harness.model.exportSettings(to: file)
        #expect(summary.documentNames.contains(AppearanceSettings.name))

        harness.model.appearanceBinding(\.soundVolume).wrappedValue = 0.1
        let report = try await harness.model.importSettings(from: file)
        #expect(report.appliedCount > 0)
        #expect(SettingsStore(directory: harness.directory).load(AppearanceSettings.self).soundVolume == 0.42)
    }

    @Test func resetAppSettingsMovesDocumentsIntoABackupFolder() async throws {
        let harness = Harness(accessibility: .granted)
        harness.model.appearanceBinding(\.soundVolume).wrappedValue = 0.42
        await harness.model.settings.flush()
        let backup = try await harness.model.resetAppSettings()
        #expect(backup != nil)
        #expect(SettingsStore(directory: harness.directory).load(AppearanceSettings.self) == AppearanceSettings.defaultValue)
    }

    @Test func copyDiagnosticsWritesAReportWithoutTouchingTheRealPasteboard() {
        let harness = Harness(accessibility: .granted)
        let clipboard = FakeClipboard()
        harness.model.copyDiagnostics(to: clipboard)
        #expect(clipboard.copiedText?.contains("sTools") == true)
    }

    /// Copy Diagnostics reports every permission's state as macOS has it now, read with the checks that never ask, so
    /// copying a report brings up no prompt.
    @Test func copyDiagnosticsReportsEveryPermissionWithoutAsking() {
        let harness = Harness(accessibility: .granted)
        harness.prober.set(.screenRecording, .denied)
        harness.prober.set(.appAudio, .unknown)
        harness.prober.set(.microphone, .notDetermined)
        harness.prober.set(.camera, .granted)
        let clipboard = FakeClipboard()
        harness.model.copyDiagnostics(to: clipboard)
        let text = clipboard.copiedText ?? ""
        #expect(text.contains("  Accessibility: granted\n"))
        #expect(text.contains("  Screen & System Audio Recording: denied\n"))
        #expect(text.contains("  App audio: unknown\n"))
        #expect(text.contains("  Microphone: not determined\n"))
        #expect(text.contains("  Camera: granted\n"))
        #expect(!text.contains("not reported"))
        #expect(harness.prober.requested.isEmpty, "nothing asked macOS for a permission")

        // A permission changed since the app last read it is reported as it is now.
        harness.prober.set(.camera, .denied)
        harness.model.copyDiagnostics(to: clipboard)
        #expect(clipboard.copiedText?.contains("  Camera: denied\n") == true)
        #expect(harness.prober.requested.isEmpty)
    }

    /// The report's header says whether hotkeys are on, Where hotkeys work and the key set the tools' keys follow.
    @Test func copyDiagnosticsSaysHowHotkeysAreSet() {
        let fresh = Harness(accessibility: .granted, hotkeys: nil)
        let clipboard = FakeClipboard()
        fresh.model.copyDiagnostics(to: clipboard)
        let header = (clipboard.copiedText ?? "").components(separatedBy: "\n\n").first ?? ""
        #expect(header.contains("\nHotkeys: on\nWhere hotkeys work: In sTools and Minecraft\nKey set: \(HotkeyKeySet.command.title)"))

        let custom = Harness(accessibility: .granted)
        custom.model.hotkeys.scope = .everywhere
        custom.model.copyDiagnostics(to: clipboard)
        let customHeader = (clipboard.copiedText ?? "").components(separatedBy: "\n\n").first ?? ""
        #expect(customHeader.contains("\nHotkeys: off\nWhere hotkeys work: Everywhere\nKey set: \(HotkeyKeySet.name(of: custom.model.hotkeys.keySet))"))
    }

    @MainActor
    @Test func resetAllToolsToDefaultResetsEveryToolButNotGeneralOrAppearance() {
        let harness = Harness(accessibility: .granted, usesRealControllers: true)
        harness.model.generalBinding(\.restoreToolsAtQuit).wrappedValue = true
        harness.model.appearanceBinding(\.soundVolume).wrappedValue = 0.1
        harness.model.controller(for: .crosshair, as: CrosshairController.self)?.settings.size = 42

        harness.model.resetAllToolsToDefault()

        #expect(harness.model.controller(for: .crosshair, as: CrosshairController.self)?.settings.size == CrosshairSettings.defaultValue.size)
        #expect(harness.model.general.restoreToolsAtQuit, "General is untouched by the per-tool reset")
        #expect(harness.model.appearance.soundVolume == 0.1, "Appearance is untouched by the per-tool reset")
    }

    @Test func resetAllToolsNamesEveryToolItResetsInSidebarOrder() {
        #expect(AppModel.resetAllToolsMessage.hasPrefix(
            "This sets the settings of Crosshair, Timer Overlay, NBB Overlay, Screen Recording, Window Backdrop, "
                + "Key Rebinder and Process Control back to their defaults."))
        #expect(AppModel.resetAllToolsMessage.contains("Screen Recording\u{2019}s sources and layout"))
    }
}
