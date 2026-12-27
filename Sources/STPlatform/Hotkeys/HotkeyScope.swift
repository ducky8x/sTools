import Foundation

/// Where a hotkey works. The raw value is the stored name.
public enum HotkeyScope: String, Codable, CaseIterable, Hashable, Sendable {
    /// Only while a recognized Minecraft instance is in front, including its menus.
    case minecraftOnly
    /// Only while sTools or a Minecraft instance is the app in front (the default). In every other app nothing is
    /// registered, so the keys reach that app untouched: a browser's ⌘1 still switches tabs.
    case sToolsAndMinecraft
    /// Whichever app is in front.
    case everywhere

    /// The app-wide chooser keeps its original choices; Minecraft only is a per-hotkey option.
    public static let appDefaults: [Self] = [.sToolsAndMinecraft, .everywhere]

    /// The choice's name in the chooser.
    public var title: String {
        switch self {
        case .minecraftOnly: "Minecraft only"
        case .sToolsAndMinecraft: "In sTools and Minecraft"
        case .everywhere: "Everywhere"
        }
    }

    func includes(_ app: HotkeyFrontApp) -> Bool {
        switch self {
        case .minecraftOnly: app == .minecraft
        case .sToolsAndMinecraft: app != .other
        case .everywhere: true
        }
    }
}

/// Distinguishes editing a key or its actions from explicitly setting (or clearing) the scope override.
public enum HotkeyScopeEdit: Equatable, Sendable {
    case keep
    case set(HotkeyScope?)

    public func applied(to current: HotkeyScope?) -> HotkeyScope? {
        switch self {
        case .keep: current
        case .set(let override): override
        }
    }
}

/// The app in front, sorted the way Where hotkeys work needs it.
public enum HotkeyFrontApp: Hashable, Sendable {
    case sTools
    /// A Minecraft instance the locator knows (spec R11 lists them all, not only the one the tools follow).
    case minecraft
    /// Any other app.
    case other
}
