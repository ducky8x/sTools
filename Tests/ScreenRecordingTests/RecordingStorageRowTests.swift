import AppKit
import STDesign
import SwiftUI
import Testing
@testable import ScreenRecording

@MainActor
struct RecordingStorageRowTests {
    private let canvas = PixelSize(width: 3840, height: 2160)

    @Test func estimateFollowsOutputSizeAndFrameRate() {
        let options = RecordingOptions(outputSize: .p1080, mode: .compressed)
        let row = RecordingStorageRow(options: .constant(options), canvas: canvas)
        let amount = 1.4.formatted(.number.precision(.fractionLength(1)))
        #expect(row.summary.contains("\(amount) GB"))
        var slow = options
        slow.frameRate = .fps30
        let smaller = RecordingStorageRow(options: .constant(slow), canvas: canvas)
        #expect(smaller.summary.contains(0.7.formatted(.number.precision(.fractionLength(1))) + " GB"))
    }

    @Test func manualQualityOnlyShowsAnEstimateInCompressedMode() {
        var options = RecordingOptions(codec: .hevc, quality: .manual(0.8))
        let raw = RecordingStorageRow(options: .constant(options), canvas: canvas)
        #expect(!raw.summary.contains("GB"))
        options.mode = .compressed
        let compressed = RecordingStorageRow(options: .constant(options), canvas: canvas)
        #expect(compressed.summary.contains("GB"))
        #expect(compressed.summary.contains("HEVC"))
    }

    @Test(arguments: RecordingMode.allCases, [1.0, 1.3])
    func summaryWrapsBelowTheChoiceInTheNarrowestWindow(mode: RecordingMode, scale: Double) {
        _ = NSApplication.shared
        _ = STFont.register()
        let row = RecordingStorageRow(options: .constant(RecordingOptions(mode: mode)), canvas: canvas)
        func height(_ content: some View) -> CGFloat {
            NSHostingView(rootView: content.frame(width: 371)
                .environment(\.stTheme, STTheme(textScale: scale))
                .environment(\.stSoundPlayer, STSoundPlayer.silent)).fittingSize.height
        }
        let choice = STChoiceRow("Storage", showsRule: false) {
            STSegmented(selection: .constant(mode), options: [.init(.raw, "Raw"), .init(.compressed, "Compressed")])
        }
        let caption = STNoteLine(row.summary)
        #expect(abs(height(row) - height(choice) - height(caption)) < 1)
    }
}
