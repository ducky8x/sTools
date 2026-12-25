/// Read-only projection of a proposed import. Never feeds preview bindings back into the tester,
/// hotkeys, global editor or the controller’s selected profile.
struct FocusedPreview {
    let scope: String
    let status = "Preview only · Not active"
    let issues: [String]
    let source: String
    let outputs: [KarabinerEvent: KarabinerEvent]

    @MainActor
    init(controller: KeyRebinderController, target: FocusedTarget?, source: String) {
        self.source = source
        switch target {
        case .application(let name, _): scope = "Only while \(name) is focused"
        case .minecraft: scope = "Only while Minecraft is focused"
        case nil: scope = "Choose an app to preview its layout."
        }
        let layout = FocusedLayout(in: controller.config?.root ?? .emptyObject, source: source)
        outputs = Dictionary(uniqueKeysWithValues: layout.pairs.map { ($0.from, $0.to) })
        var issues = layout.issues
        if let target {
            if target.isGameOrRuntime {
                issues.append("Minecraft is unavailable. Java and the launcher don\u{2019}t identify the game window.")
            } else if target.condition == nil {
                issues.append("This app has no supported bundle identifier.")
            }
        }
        if !controller.canEdit || controller.config == nil {
            issues.append("Karabiner-Elements or its settings are unavailable for editing.")
        } else if source == controller.currentProfile {
            issues.append("These mappings already belong to the global profile. Previewing them won\u{2019}t restrict them to one app.")
        } else if issues.isEmpty, let target, let root = controller.config?.root, let destination = controller.currentProfile {
            do {
                _ = try FocusedRulePlan(in: root, target: target, source: source, destination: destination)
            } catch FocusedRulePlan.Problem.monitoringUnavailable {
                issues.append("Karabiner-Elements can\u{2019}t confirm which app is in front. Check its app monitoring settings.")
            } catch {
                issues.append("A mapping in \(destination) may conflict, or sTools can\u{2019}t verify rule priority.")
            }
        }
        self.issues = issues
    }

    func cap(_ event: KarabinerEvent, keyboard: KeyboardLayout) -> KeyCapState {
        KeyCapState(output: outputs[event].map { KeyLegend.short(for: $0, layout: keyboard) })
    }

    func description(of event: KarabinerEvent) -> String {
        let mapping = outputs[event].map { "Preview from \(source): \(KeyNames.name(for: $0))" } ?? "No mapping in this preview"
        return "\(KeyNames.name(for: event)). \(mapping). Not active."
    }
}
