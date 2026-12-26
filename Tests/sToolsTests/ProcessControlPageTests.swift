import STDesign
import STPlatform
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
        let page = ProcessControlPage(model: harness.model, initial: sample)
            .environment(\.stTheme, harness.model.theme)
            .environment(\.stWindowIsVisible, false)
        let frame = CGSize(width: 680 - 236, height: 500)
        let host = NSHostingController(rootView: page)
        #expect(host.sizeThatFits(in: frame).width <= frame.width)
        #expect(distinctColors(in: renderBitmap(page, size: frame)) > 10)
        #expect(GoCommand.processControl.route == .processControl)
    }
}
