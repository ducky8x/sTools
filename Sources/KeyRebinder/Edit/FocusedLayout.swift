import Foundation

/// A proposed scope, not an observation of which app is in front.
enum FocusedTarget: Equatable, Sendable {
    case application(name: String, bundleID: String)
    case minecraft

    // Reject obvious proxies even through the ordinary app picker. This filter cannot identify a game.
    var isGameOrRuntime: Bool {
        guard case .application(let name, let id) = self else { return true }
        let identity = (name + " " + id).lowercased().replacingOccurrences(of: " ", with: "")
        return ["minecraft", "mojang", "prismlauncher", "multimc", "java", "jdk", "jvm"].contains { identity.contains($0) }
    }

    var condition: JSONValue? {
        guard case .application(_, let id) = self, !isGameOrRuntime,
              id.range(of: #"\A[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+\z"#, options: .regularExpression) != nil else { return nil }
        let pattern = "^" + id.replacingOccurrences(of: ".", with: "\\.") + "$"
        return ["type": "frontmost_application_if", "bundle_identifiers": [.string(pattern)]]
    }
}

/// A snapshot of a layout, independent of the selected global profile.
struct FocusedLayout: Sendable {
    struct Pair: Sendable {
        let from: KarabinerEvent
        let to: KarabinerEvent

        init?(_ entry: JSONValue) {
            guard entry.members?.count == 2, let input = entry["from"], let output = entry["to"]?.arrayValue,
                  output.count == 1 else { return nil }
            from = KarabinerEvent(json: input)
            to = KarabinerEvent(json: output[0])
            let table = KeyTable.shared
            for event in [from, to] {
                guard case .key = event, let key = table.entry(for: event), key.canBeSource, key.canBeTarget,
                      ["letters", "numbers", "controls_symbols", "arrows"].contains(key.category),
                      !table.isModifier(event), table.canonical(event) == event else { return nil }
            }
            guard from != to else { return nil }
        }
    }

    let source: String
    let pairs: [Pair]
    let issues: [String]

    init(in root: JSONValue, source: String) {
        self.source = source
        guard let profile = Self.uniqueProfile(in: root, named: source) else {
            pairs = []
            issues = ["The layout profile is missing or ambiguous."]
            return
        }
        var issues: [String] = []
        if (profile["complex_modifications"]?["rules"] ?? .emptyArray) != .emptyArray {
            issues.append("Complex rules aren\u{2019}t included.")
        }
        if (profile["fn_function_keys"] ?? .emptyArray) != .emptyArray {
            issues.append("Function key settings aren\u{2019}t included.")
        }
        if (profile["devices"] ?? .emptyArray).arrayValue?.allSatisfy({
            $0.hasUniqueFields && ($0["simple_modifications"] ?? .emptyArray) == .emptyArray && ($0["fn_function_keys"] ?? .emptyArray) == .emptyArray
        }) != true {
            issues.append("Device rebinds aren\u{2019}t included.")
        }
        let entries = profile["simple_modifications"]?.arrayValue ?? []
        var candidates: [Pair] = []
        for (index, entry) in entries.enumerated() {
            if let pair = Pair(entry) { candidates.append(pair) }
            else { issues.append("Simple Modification \(index + 1) isn\u{2019}t a supported key pair.") }
        }
        let inputs = Dictionary(grouping: candidates, by: \.from)
        let outputs = Dictionary(grouping: candidates, by: \.to)
        pairs = candidates.filter { inputs[$0.from]?.count == 1 && outputs[$0.to]?.count == 1 }
        if pairs.count != candidates.count { issues.append("More than one mapping uses the same input or output.") }
        if entries.isEmpty { issues.append("No Simple Modifications to preview.") }
        self.issues = issues
    }

    static func uniqueProfile(in root: JSONValue, named name: String) -> JSONValue? {
        guard root.hasUniqueFields, !name.isEmpty, let profiles = root["profiles"]?.arrayValue,
              profiles.allSatisfy({ $0.hasUniqueFields && $0["name"]?.stringValue != nil }) else { return nil }
        let matches = profiles.filter { $0["name"]?.stringValue == name }
        guard matches.count == 1, let profile = matches.first,
              profile["complex_modifications"]?.hasUniqueFields != false else { return nil }
        return profile
    }

    func rule(for target: FocusedTarget, id: UUID) -> JSONValue? {
        guard let condition = target.condition, !pairs.isEmpty, issues.isEmpty else { return nil }
        let manipulators: [JSONValue] = pairs.map { pair in
            ["type": "basic", "conditions": [condition],
             "from": pair.from.json.setting("modifiers", ["optional": ["any"]]), "to": pair.to.toValue]
        }
        return ["description": .string("sTools · Focus v1 · \(id)"), "manipulators": .array(manipulators)]
    }
}

extension JSONValue {
    var hasUniqueFields: Bool {
        guard let members else { return false }
        return Set(members.map(\.key)).count == members.count
    }
}
