import AVFoundation
import Foundation
import Testing
import VideoToolbox
@testable import ScreenRecording

@Suite("Recording storage")
struct RecordingStorageTests {
    private let hd = PixelSize(width: 1920, height: 1080)

    private func videoProperties(_ options: RecordingOptions, size: PixelSize) throws -> [String: Any] {
        let config = WriterConfiguration(options: options, baseName: "test", canvas: size, audioTrackNames: [])
        let settings = RecordingWriter.videoSettings(for: config, allowsHardwareEncoder: false)
        return try #require(settings[AVVideoCompressionPropertiesKey] as? [String: Any])
    }

    @Test func compressedSettingsReduceTheVideoBudget() throws {
        let options = try JSONDecoder().decode(RecordingOptions.self, from: Data(#"{"mode":"compressed"}"#.utf8))
        let properties = try videoProperties(options, size: hd)
        #expect(properties[AVVideoAverageBitRateKey] as? Int == 3_110_400)
    }

    @Test(arguments: [#"{}"#, #"{"mode":"other"}"#, #"{"mode":5}"#])
    func oldAndUnknownModesKeepTheOriginalRate(json: String) throws {
        let options = try JSONDecoder().decode(RecordingOptions.self, from: Data(json.utf8))
        #expect(options.mode == .raw)
        let properties = try videoProperties(options, size: hd)
        #expect(properties[AVVideoAverageBitRateKey] as? Int == 12_441_600)
        #expect(properties[kVTCompressionPropertyKey_DataRateLimits as String] == nil)
    }

    @Test func switchingBackRestoresManualQualityAfterReload() throws {
        let original = RecordingOptions(mode: .compressed, codec: .hevc, quality: .manual(0.92))
        var saved = try JSONDecoder().decode(RecordingOptions.self, from: JSONEncoder().encode(original))
        #expect(saved == original)
        let compressed = try videoProperties(saved, size: hd)
        #expect(compressed[AVVideoQualityKey] == nil)
        #expect(compressed[AVVideoAverageBitRateKey] as? Int == 2_177_280)
        saved.mode = .raw
        let raw = try videoProperties(saved, size: hd)
        #expect(raw[AVVideoQualityKey] as? Double == 0.92)
        #expect(raw[AVVideoAverageBitRateKey] == nil)
    }

    @Test(arguments: VideoCodec.allCases, FrameRate.allCases)
    func compressedUsesAtMostAQuarterOfTheOriginalBudget(codec: VideoCodec, fps: FrameRate) throws {
        for size in [WriterFixture.size, hd, PixelSize(width: 2560, height: 1440), PixelSize(width: 3840, height: 2160)] {
            let options = RecordingOptions(frameRate: fps, mode: .compressed, codec: codec)
            let rawRate = RecordingWriter.automaticBitRate(canvas: size, frameRate: fps.rawValue, codec: codec)
            let properties = try videoProperties(options, size: size)
            let rate = try #require(properties[AVVideoAverageBitRateKey] as? Int)
            #expect(rate > 0 && rate <= rawRate / 4)
            #expect(rate <= (codec == .hevc ? 4_000_000 : 5_500_000))
            #expect(properties[AVVideoExpectedSourceFrameRateKey] as? Int == fps.rawValue)
            if let limits = properties[kVTCompressionPropertyKey_DataRateLimits as String] as? [Int] {
                #expect(codec == .h264)
                #expect(limits == [rate * 3 / 10, 2])
            }
        }
    }
}
