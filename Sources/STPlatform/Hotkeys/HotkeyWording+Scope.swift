import Foundation

extension HotkeyWording {
    /// What the Hotkeys page has set for every hotkey, in one line for the other places that edit one (a tool page's
    /// Hotkey row, the Key Rebinder's key panel): "Hotkeys work in sTools and Minecraft · Key set: ⌘1–⌘5", "Hotkeys
    /// work in every app · Key set: Custom". Recognizing Minecraft needs Accessibility (`HotkeyFrontAppWatcher`), so
    /// without it In sTools and Minecraft means sTools alone, as the Hotkeys page says under Where hotkeys work:
    /// "Hotkeys work only in sTools until Accessibility is allowed · Key set: ⌘1–⌘5".
    public static func whereAndKeySet(scope: HotkeyScope, keySet: HotkeyKeySet?, accessibilityGranted: Bool,
                                      forBinding: Bool = false) -> String {
        let place = switch scope {
        case .minecraftOnly:
            accessibilityGranted ? "only in Minecraft" : "nowhere until Accessibility is allowed"
        case .sToolsAndMinecraft:
            accessibilityGranted ? "in sTools and Minecraft" : "only in sTools until Accessibility is allowed"
        case .everywhere: "in every app"
        }
        let subject = forBinding ? "This hotkey works" : "Hotkeys work"
        return "\(subject) \(place) · Key set: \(HotkeyKeySet.name(of: keySet))"
    }

    /// The typing note for where hotkeys work (`HotkeyCombo.interferesWithTyping`): with Everywhere no other app gets
    /// the key; with In sTools and Minecraft other apps do, and only Minecraft loses it. Nil for every other
    /// combination.
    public static func typingNote(for combo: HotkeyCombo, scope: HotkeyScope) -> String? {
        switch scope {
        case .everywhere:
            return typingNote(for: combo)
        case .minecraftOnly, .sToolsAndMinecraft:
            guard combo.interferesWithTyping else { return nil }
            return "While hotkeys are on, Minecraft never gets \(combo.displayString), even in chat or the seed field."
        }
    }
}
