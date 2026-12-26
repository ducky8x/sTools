import Darwin
import ScreenRecording
import STPlatform
import TimerOverlay

struct ProcessControlRules: SettingsDocument {
    static let name = "processControl"
    static let version = 2
    static let defaultValue = ProcessControlRules()

    // The old switch explicitly promised that it would not start recording.
    static func migrate(from oldVersion: Int, _ raw: [String: Any]) throws -> [String: Any] {
        guard oldVersion == 1, var tools = raw["tools"] as? [String: String],
              tools[ToolID.screenRecording.rawValue] == Action.enable.rawValue else { return raw }
        var updated = raw
        tools[ToolID.screenRecording.rawValue] = nil
        updated["tools"] = tools
        return updated
    }

    enum Action: String, Codable, CaseIterable {
        case unchanged = "Leave as is"
        case enable = "Turn on"
        case disable = "Turn off"
    }

    var ninjabrain: SessionNinjabrain?
    var apps: [SessionAppRule]?
    private var tools: [String: Action] = [:]

    subscript(tool: ToolID) -> Action {
        get { tools[tool.rawValue] ?? .unchanged }
        set { tools[tool.rawValue] = newValue == .unchanged ? nil : newValue }
    }

    var hasRules: Bool {
        ninjabrain?.openOnStart == true || apps?.contains(where: \.openOnStart) == true ||
            ToolID.allCases.contains { $0.hasSwitch && self[$0] != .unchanged }
    }
}

extension AppModel {
    func editNinjabrain(_ rule: SessionNinjabrain?) {
        guard rule != processRules.ninjabrain else { return }
        ninjabrainStartup.cancel()
        processRules.ninjabrain = rule
        settings.save(processRules)
        updateProcessWatcher()
    }

    func changeProcessRule(_ tool: ToolID, to action: ProcessControlRules.Action) {
        guard tool.hasSwitch, processRules[tool] != action else { return }
        priorToolStates[tool] = nil
        processRules[tool] = action
        settings.save(processRules)
        updateProcessWatcher()
    }

    func editSessionApps(_ apps: [SessionAppRule]) {
        for old in processRules.apps ?? [] {
            let updated = apps.first { $0.id == old.id }
            if updated?.openOnStart != true || (old.closeOnExit && updated?.closeOnExit != true) {
                sessionApps.forget(old.id)
            }
        }
        processRules.apps = apps
        settings.save(processRules)
        updateProcessWatcher()
    }

    func applySession(_ event: ProcessSession.Event) {
        var messages: [String] = []
        for tool in ToolID.allCases where tool.hasSwitch {
            let target: Bool
            switch event {
            case .start:
                let action = processRules[tool]
                guard action != .unchanged else { continue }
                target = action == .enable
            case .end:
                guard let original = priorToolStates.removeValue(forKey: tool) else { continue }
                target = original
            }
            let original = isOn(tool)
            if event == .start && target, let result = startSessionRun(tool) {
                if !original && isOn(tool) { priorToolStates[tool] = false }
                messages.append(result)
                continue
            }
            guard target != original else {
                messages.append("\(tool.title) was already \(target ? "on" : "off").")
                continue
            }
            if !target && isBusyForProcessControl(tool) {
                messages.append("\(tool.title) stayed on because it was busy.")
                continue
            }
            setTool(tool, on: target)
            if isOn(tool) == target {
                if event == .start { priorToolStates[tool] = original }
                messages.append("\(tool.title) turned \(target ? "on" : "off").")
            } else {
                messages.append("\(tool.title) needs Accessibility.")
            }
        }
        let rules = processRules.apps ?? []
        if event == .end {
            ninjabrainStartup.cancel()
            messages += sessionApps.end(rules, in: sessionWorkspace)
        }
        lastProcessResult = messages.isEmpty ? nil : messages.joined(separator: " ")
        if event == .start {
            let report: @MainActor (String) -> Void = { [weak self] result in
                self?.lastProcessResult = [self?.lastProcessResult, result].compactMap { $0 }.joined(separator: " ")
            }
            ninjabrainStartup.start(processRules.ninjabrain, report: report)
            sessionApps.start(rules, in: sessionWorkspace, report: report)
        }
    }

    // Restoring switches at session end must never start a countdown or recording.
    private func startSessionRun(_ tool: ToolID) -> String? {
        if tool == .timerOverlay, let timerOverlay {
            guard timerOverlay.phase == .idle else { return "Timer Overlay was already busy." }
            let started = timerOverlay.isEnabled ? timerOverlay.start() : timerOverlay.startFromSwitch()
            return started ? "Timer started." : "Timer Overlay needs Accessibility."
        }
        if tool == .screenRecording, let recorder = controller(for: tool, as: ScreenRecordingController.self) {
            guard recorder.phase == .idle else { return "Screen Recording was already busy." }
            // A restored switch can be on with no recording in progress.
            let press = recorder.toggleRecording()
            let effects = [press].compactMap(HotkeyConfirmation.recordingEffect)
            confirm(effects)
            return effects.isEmpty ? "Recording requested." : HotkeyConfirmation.summary(effects)
        }
        return nil
    }

    private func isBusyForProcessControl(_ tool: ToolID) -> Bool {
        if tool == .screenRecording, let recorder = controller(for: tool, as: ScreenRecordingController.self) {
            return recorder.phase != .idle
        }
        if tool == .timerOverlay, let timerOverlay {
            return timerOverlay.status != .off && timerOverlay.status != .ready
        }
        return false
    }
}

extension AppModel {
    /// Only the live app watches game processes. Tests drive session events directly.
    func updateProcessWatcher() {
        guard processRules.hasRules else { return stopProcessWatcher() }
        guard monitorsProcessRules else { return }
        guard processWatcher == nil else { return }
        processWatcher = Task { @MainActor [weak self] in
            var session = ProcessSession()
            while !Task.isCancelled {
                guard self != nil else { return }
                self?.checkGames(&session)
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
        }
    }

    func stopProcessWatcher() {
        processWatcher?.cancel()
        processWatcher = nil
        ninjabrainStartup.cancel()
        sessionApps.cancel()
        priorToolStates.removeAll()
    }

    private func checkGames(_ session: inout ProcessSession) {
        guard prologue == nil, accessibilityGranted else { return }
        let games = Set(minecraft.instances.map { ProcessSession.Game(pid: $0.window.processID, launch: $0.launchDate) })
        var running = Set<ProcessSession.Game>()
        for game in games.union(session.games) {
            guard game.pid > 0 else { return }
            if let start = ProcessStartTime.date(for: game.pid) {
                if start == game.launch { running.insert(game) }
            } else if kill(game.pid, 0) == 0 || errno != ESRCH {
                // An unreadable process may still be running.
                return
            }
        }
        if let event = session.observe(games, running: running) { applySession(event) }
    }
}
