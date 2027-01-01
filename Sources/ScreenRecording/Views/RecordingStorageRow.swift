import STDesign
import SwiftUI

struct RecordingStorageRow: View {
    @Binding var options: RecordingOptions
    let canvas: PixelSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            STChoiceRow("Storage", showsRule: false) {
                STSegmented(selection: $options.mode, options: [.init(.raw, "Raw"), .init(.compressed, "Compressed")])
            }
            STNoteLine(summary)
        }
    }

    var summary: String {
        let codec = options.codec == .hevc ? "HEVC" : "H.264"
        if options.mode == .raw, case .manual = options.quality {
            return "Raw uses your manual \(codec) quality. File size varies with the scene."
        }
        let rate = RecordingWriter.automaticBitRate(
            canvas: LayoutMath.outputSize(options.outputSize, canvas: canvas),
            frameRate: options.frameRate.framesPerSecond, codec: options.codec, mode: options.mode)
        let gigabytes = Double(rate) * 3600 / 8 / 1_000_000_000
        let amount = gigabytes.formatted(.number.precision(.fractionLength(1)))
        let detail = options.mode == .raw
            ? "Raw uses standard \(codec) encoding."
            : "Fast motion may look softer with \(codec) compression."
        return "Targets \(amount) GB of video per hour. \(detail)"
    }
}
