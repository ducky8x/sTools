import Foundation
import NBBOverlay
import STPlatform
import Testing
@testable import sTools

private struct RunningBot: NBBCopiesScanning {
    func scan() -> [NBBCopy] {
        [NBBCopy(pid: 123, startedAt: nil, arguments: [], holdsAPI: false)]
    }
}

@MainActor
struct ProcessControlNinjabrainTests {
    private func jar(_ h: Harness) throws -> URL {
        try FileManager.default.createDirectory(at: h.directory, withIntermediateDirectories: true)
        let file = h.directory.appending(path: "Ninjabrain Bot.jar")
        try Data().write(to: file)
        return try #require(SessionNinjabrain.choice(file))
    }

    @Test func launchesOnlyOnceAndLeavesTheBotOpen() async throws {
        let h = Harness()
        let file = try jar(h)
        let model = h.model
        var requests: [URL] = []
        model.ninjabrainStartup.scanner = NoNBBCopiesScanner()
        model.ninjabrainStartup.open = { requests.append($0) }
        model.editNinjabrain(.init(file: file, openOnStart: false))
        #expect(!model.processRules.hasRules)
        model.applySession(.start)
        model.applySession(.end)
        model.editNinjabrain(.init(file: file, openOnStart: true))
        #expect(model.processRules.hasRules)
        model.applySession(.start)
        model.applySession(.start)
        #expect(await waitUntil { !requests.isEmpty })
        model.applySession(.end)
        #expect(requests == [file])
        #expect(model.lastProcessResult == nil)

        model.ninjabrainStartup.scanner = RunningBot()
        model.applySession(.start)
        #expect(await waitUntil { model.lastProcessResult?.contains("already open") == true })
        #expect(requests == [file])
    }

    @Test func handlesMissingFilesLaunchErrorsAndCancelledRequests() async throws {
        let h = Harness()
        let model = h.model
        let file = try jar(h)
        let rule = SessionNinjabrain(file: file, openOnStart: true)
        var attempts = 0
        model.ninjabrainStartup.scanner = NoNBBCopiesScanner()
        model.ninjabrainStartup.open = { _ in
            attempts += 1
            throw CocoaError(.fileReadUnknown)
        }
        model.editNinjabrain(rule)
        model.applySession(.start)
        model.applySession(.end)
        model.applySession(.start)
        model.editNinjabrain(nil)
        model.editNinjabrain(rule)
        model.applySession(.start)
        #expect(await waitUntil { model.lastProcessResult?.contains("Couldn’t open") == true })
        model.applySession(.end)
        let other = file.deletingLastPathComponent().appending(path: "Other.jar")
        try FileManager.default.moveItem(at: file, to: other)
        #expect(SessionNinjabrain.choice(other) == nil)
        model.applySession(.start)
        #expect(await waitUntil { model.lastProcessResult?.contains("again") == true })
        #expect(attempts == 1)
    }

    @Test func oldRulesStayOffAndTheJarStaysLocal() async throws {
        let old = try JSONDecoder().decode(ProcessControlRules.self, from: Data(#"{"tools":{}}"#.utf8))
        #expect(old.ninjabrain == nil)
        let h = Harness()
        let rule = SessionNinjabrain(file: try jar(h), openOnStart: true)
        h.model.editNinjabrain(rule)
        await h.store.flush()
        #expect(SettingsStore(directory: h.directory).load(ProcessControlRules.self).ninjabrain == rule)
        let file = h.directory.appending(path: "local.stools-settings")
        let exported = try await h.model.exportSettings(to: file)
        #expect(!exported.documentNames.contains(ProcessControlRules.name))
        h.model.resetAllToolsToDefault()
        #expect(h.model.processRules.ninjabrain == nil)
    }
}
