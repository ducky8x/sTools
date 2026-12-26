import AppKit

/// Persist a bundle ID, never a process ID or a personal installation path.
struct SessionAppRule: Codable, Equatable, Identifiable {
    let id: String
    let name: String
    var closeOnExit = false
    var openOnStart = false
    var cpuLimit: Int?
    var memoryLimit: Int?

    func exceeds(cpu: Double?, bytes: UInt64?) -> Bool {
        if let cpuLimit, let cpu, cpu * 100 >= Double(cpuLimit) { return true }
        if let memoryLimit, let bytes, Double(bytes) / 1_073_741_824 >= Double(memoryLimit) { return true }
        return false
    }
}

struct SessionAppInstance: Hashable {
    let bundle: String
    let pid: Int32
    let launch: Date
}

@MainActor
protocol SessionWorkspace {
    func isRunning(_ bundle: String) -> Bool
    func launch(_ bundle: String) async throws -> SessionAppInstance
    func quit(_ instance: SessionAppInstance) -> Bool
}

@MainActor
final class SessionApps {
    private var generation = UUID()
    private var pending = Set<String>()
    private var owned: [String: SessionAppInstance] = [:]

    func forget(_ id: String) {
        pending.remove(id)
        owned.removeValue(forKey: id)
    }

    func start(_ rules: [SessionAppRule], in workspace: any SessionWorkspace,
               report: @escaping @MainActor (String) -> Void) {
        let session = generation
        for rule in rules where rule.openOnStart {
            guard !workspace.isRunning(rule.id) else {
                report("\(rule.name) was already open.")
                continue
            }
            guard pending.insert(rule.id).inserted else { continue }
            Task { @MainActor [weak self] in
                guard self?.generation == session, self?.pending.contains(rule.id) == true else { return }
                do {
                    let instance = try await workspace.launch(rule.id)
                    guard let self, generation == session, pending.remove(rule.id) != nil else { return }
                    if rule.closeOnExit && instance.bundle == rule.id { owned[rule.id] = instance }
                    report("Opened \(rule.name).")
                } catch {
                    guard let self, generation == session, pending.remove(rule.id) != nil else { return }
                    report("Couldn’t open \(rule.name).")
                }
            }
        }
    }

    /// Dropping a session on shutdown or reset must never quit another app.
    func cancel() {
        generation = UUID()
        pending.removeAll()
        owned.removeAll()
    }

    func end(_ rules: [SessionAppRule], in workspace: any SessionWorkspace) -> [String] {
        defer { cancel() }
        return rules.compactMap { rule in
            guard rule.openOnStart, rule.closeOnExit, let instance = owned.removeValue(forKey: rule.id) else { return nil }
            return workspace.quit(instance) ? "Asked \(rule.name) to quit." : "Skipped closing \(rule.name)."
        }
    }
}

@MainActor
struct MacSessionWorkspace: SessionWorkspace {
    static func allowed(_ id: String) -> Bool {
        let lower = id.lowercased()
        return !id.isEmpty && id != Bundle.main.bundleIdentifier &&
            !lower.hasPrefix("com.ducky8x.stools") && !lower.contains("minecraft") &&
            !lower.contains("mojang") && !lower.contains("java") &&
            !["com.apple.finder", "com.apple.systemevents", "com.apple.dock", "com.apple.loginwindow"].contains(lower)
    }

    static func choice(_ url: URL) -> SessionAppRule? {
        let path = url.resolvingSymlinksInPath()
        guard path.pathExtension == "app", !path.path.hasPrefix("/System/Library/"),
              !path.path.contains(".app/Contents/"), let bundle = Bundle(url: path),
              let id = bundle.bundleIdentifier, allowed(id),
              bundle.object(forInfoDictionaryKey: "LSBackgroundOnly") as? Bool != true,
              bundle.object(forInfoDictionaryKey: "LSUIElement") as? Bool != true,
              let executable = bundle.executableURL, !["java", "javaw"].contains(executable.lastPathComponent.lowercased())
        else { return nil }
        return SessionAppRule(id: id, name: path.deletingPathExtension().lastPathComponent, openOnStart: false)
    }

    func isRunning(_ bundle: String) -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: bundle).contains { !$0.isTerminated }
    }

    static func identify(_ app: NSRunningApplication) -> SessionAppInstance? {
        guard app.activationPolicy == .regular, !app.isTerminated,
              let url = app.bundleURL, let id = app.bundleIdentifier, choice(url)?.id == id,
              let date = app.launchDate, app.processIdentifier > 0,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        return SessionAppInstance(bundle: id, pid: app.processIdentifier, launch: date)
    }

    func launch(_ bundle: String) async throws -> SessionAppInstance {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle),
              Self.choice(url)?.id == bundle, !isRunning(bundle) else { throw CocoaError(.fileReadUnknown) }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.promptsUserIfNeeded = false
        let requested = Date()
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        guard let instance = Self.identify(app), instance.bundle == bundle, instance.launch >= requested
        else { throw CocoaError(.fileReadUnknown) }
        return instance
    }

    func quit(_ instance: SessionAppInstance) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: instance.pid),
              Self.identify(app) == instance else { return false }
        return app.terminate()
    }
}

/// Warnings last only while a selected app stays above its limit for three consecutive readings.
struct ProcessWarnings {
    private var counts: [SessionAppInstance: Int] = [:]

    mutating func update(_ high: Set<SessionAppInstance>) -> Set<SessionAppInstance> {
        counts = Dictionary(uniqueKeysWithValues: high.map { ($0, min(3, counts[$0, default: 0] + 1)) })
        return Set(counts.compactMap { $0.value == 3 ? $0.key : nil })
    }
}
