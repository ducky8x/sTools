import STPlatform
import Testing
@testable import sTools

@MainActor
private final class FrontApp: FrontmostAppObserving {
    var frontmostProcessID: Int32? {
        didSet { onChange?() }
    }
    var onChange: (@MainActor () -> Void)?
}

@MainActor
struct HotkeyAccessibilityTests {
    @Test func revocationDropsMinecraftHotkeysUntilAFreshDetection() async {
        let game = HotkeyBinding(combo: HotkeyCombo(keyCode: 18, modifiers: .command),
                                 actions: [.startTimer], scopeOverride: .minecraftOnly)
        let shared = HotkeyBinding(combo: HotkeyCombo(keyCode: 19, modifiers: .command),
                                   actions: [.toggle(.crosshair)], scopeOverride: .sToolsAndMinecraft)
        let global = HotkeyBinding(combo: HotkeyCombo(keyCode: 20, modifiers: .command),
                                   actions: [.profile(.next)], scopeOverride: .everywhere)
        let registrar = FakeHotkeyRegistrar()
        let instance = fakeInstance(pid: 200)
        let harness = Harness(instances: [instance], hotkeyRegistrar: registrar,
                              hotkeys: HotkeySettings(isEnabled: true, bindings: [game, shared, global]))
        let model = harness.model
        let front = FrontApp()
        front.frontmostProcessID = instance.window.processID
        model.minecraft.refresh()
        model.hotkeyFrontApp = HotkeyFrontAppWatcher(center: model.hotkeys, frontmost: front, minecraft: model.minecraft,
                                                     ownProcessID: 10, isRunning: { _ in true },
                                                     hasAccessibility: { [prober = harness.prober] in
                                                         prober.status(for: .accessibility) == .granted
                                                     })
        model.hotkeyFrontApp?.start()
        let all = [game.id: game.combo, shared.id: shared.combo, global.id: global.combo]
        #expect(registrar.registered == all)

        harness.prober.set(.accessibility, .denied)
        model.permissions.refresh([.accessibility])
        model.reconcileAccessibility()
        #expect(registrar.registered == [global.id: global.combo])

        // The locator still lists the game, and its process never quit.
        front.frontmostProcessID = 10
        #expect(registrar.registered == [shared.id: shared.combo, global.id: global.combo])
        front.frontmostProcessID = instance.window.processID
        #expect(registrar.registered == [global.id: global.combo])

        harness.source.instances = []
        harness.prober.set(.accessibility, .granted)
        model.permissions.refresh([.accessibility])
        front.frontmostProcessID = instance.window.processID
        #expect(registrar.registered == [global.id: global.combo])
        model.reconcileAccessibility()
        #expect(registrar.registered == [global.id: global.combo])

        harness.source.instances = [instance]
        model.minecraft.refresh()
        #expect(await waitUntil { registrar.registered == all })
    }
}
