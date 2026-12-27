import AppKit
import NBBOverlay

/// JARs have no app bundle ID. Keep this launch-only rule separate from app ownership and quit requests.
struct SessionNinjabrain: Codable, Equatable {
    let file: URL
    var openOnStart: Bool

    static func choice(_ url: URL) -> URL? {
        guard url.isFileURL, url.host().map({ $0.isEmpty || $0 == "localhost" }) ?? true else { return nil }
        let file = url.resolvingSymlinksInPath()
        guard file.lastPathComponent.lowercased().hasPrefix("ninjabrain"),
              file.pathExtension.lowercased() == "jar",
              (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              FileManager.default.isReadableFile(atPath: file.path) else { return nil }
        return file
    }
}

@MainActor
final class NinjabrainStartup {
    var scanner: any NBBCopiesScanning = LiveNBBCopiesScanner()
    var open: @MainActor (URL) async throws -> Void = { file in
        let launcher = URL(fileURLWithPath: "/System/Library/CoreServices/JavaLauncher.app")
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        _ = try await NSWorkspace.shared.open([file], withApplicationAt: launcher, configuration: config)
    }
    private var pending: Task<Void, Never>?

    func cancel() {
        pending?.cancel()
        pending = nil
    }

    func start(_ rule: SessionNinjabrain?, report: @escaping @MainActor (String) -> Void) {
        guard let rule, rule.openOnStart, pending == nil else { return }
        pending = Task { [scanner, open] in
            guard !Task.isCancelled else { return }
            let running = await Task.detached(priority: .utility) { !scanner.scan().isEmpty }.value
            guard !Task.isCancelled else { return }
            guard !running else { return report("Ninjabrain Bot was already open.") }
            guard SessionNinjabrain.choice(rule.file) == rule.file else {
                return report("Choose the Ninjabrain Bot JAR again in Apps.")
            }
            do {
                try await open(rule.file)
                if !Task.isCancelled { report("Asked Ninjabrain Bot to open.") }
            } catch {
                if !Task.isCancelled { report("Couldn’t open Ninjabrain Bot. Check Java and the selected JAR.") }
            }
        }
    }
}
