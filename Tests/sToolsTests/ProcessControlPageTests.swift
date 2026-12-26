import STDesign
@testable import STPlatform
import SwiftUI
import Testing
@testable import sTools

@MainActor
struct ProcessControlPageTests {
    @Test func monitoringFitsTheMinimumWindow() async {
        let sample = await ProcessControlSampler().sample([Int32(-1): "An app with a very long name"])
        let harness = Harness()
        harness.model.editSessionApps([SessionAppRule(id: "example", name: String(repeating: "Long name ", count: 8),
                                                   closeOnExit: true, openOnStart: true, cpuLimit: 100)])
        harness.model.editNinjabrain(.init(file: URL(fileURLWithPath: "/Applications/Ninjabrain-Bot.jar"),
                                            openOnStart: true))
        let page = ProcessControlPage(model: harness.model, initial: sample)
            .environment(\.stTheme, harness.model.theme)
            .environment(\.stWindowIsVisible, false)
        let frame = CGSize(width: 680 - 236, height: 500)
        let host = NSHostingController(rootView: page)
        #expect(host.sizeThatFits(in: frame).width <= frame.width)
        #expect(distinctColors(in: renderBitmap(page, size: frame)) > 10)
        harness.model.theme.textScale = 1.3
        #expect(host.sizeThatFits(in: frame).width <= frame.width)
        #expect(GoCommand.processControl.route == .processControl)
    }
}

struct ProcessControlOrderTests {
    @Test func sortsLiveReadingsNumericallyWithMissingValuesLast() {
        var apps = [
            ProcessControlSampler.App(id: 4, name: "A", coreFraction: nil, bytes: nil),
            .init(id: 3, name: "App 10", coreFraction: 1.2, bytes: 12_000_000),
            .init(id: 2, name: "App 2", coreFraction: 0.9, bytes: 2_000_000_000),
            .init(id: 1, name: "App 2", coreFraction: 0.9, bytes: 2_000_000_000)
        ]
        var order = RunningAppOrder()
        func ids() -> [Int32] { order.sorted(apps).map(\.id) }
        #expect(ids() == [4, 1, 2, 3])
        order.select(.cpu)
        #expect(ids() == [3, 1, 2, 4])
        order.select(.cpu)
        #expect(ids() == [1, 2, 3, 4])
        order.select(.memory)
        #expect(ids() == [1, 2, 3, 4])
        order.select(.memory)
        #expect(ids() == [3, 1, 2, 4])
        apps[0] = .init(id: 4, name: "A", coreFraction: 0, bytes: 0)
        #expect(ids() == [4, 3, 1, 2])
        order.select(.app)
        #expect(ids() == [4, 1, 2, 3])
        order.select(.app)
        #expect(ids() == [3, 1, 2, 4])
    }
}
