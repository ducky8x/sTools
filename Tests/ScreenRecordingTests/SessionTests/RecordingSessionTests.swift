import CoreMedia
import CoreVideo
import Foundation
import os
import STPlatform
import Testing
@testable import ScreenRecording

/// The order fake sources stopped in, by the names the test gave them.
final class StopLog: @unchecked Sendable {
    private let names = OSAllocatedUnfairLock(initialState: [String]())
    func append(_ name: String) { names.withLock { $0.append(name) } }
    var all: [String] { names.withLock { $0 } }
}

/// Waits `duration` whether or not the task is canceled, as ScreenCaptureKit, AVFoundation and Core Audio finish
/// starting a source even when the task that asked has been canceled since.
func uncancellableWait(_ duration: Duration) async {
    await Task.detached { try? await Task.sleep(for: duration) }.value
}

/// How far a fake source got: starts begun and finished, stops begun. A test waits on these to see that a start or a
/// stop is under way, or done, instead of guessing how long it takes.
struct SourceProgress: Sendable, Equatable {
    var startsBegun = 0
    var startsFinished = 0
    var stopsBegun = 0
}

/// Holds a fake source's start (or its stop) until the test opens it, canceled or not, so a test can check what
/// happens while a source is still starting without racing a timer (a busy test process can stall the main actor for
/// longer than any start time a test could afford to wait).
final class StartGate: @unchecked Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (isOpen: false, waiting: [CheckedContinuation<Void, Never>]()))

    func wait() async {
        await withCheckedContinuation { continuation in
            let goesNow = state.withLock { state in
                if state.isOpen { return true }
                state.waiting.append(continuation)
                return false
            }
            if goesNow { continuation.resume() }
        }
    }

    /// Lets every start held so far, and every later one, finish.
    func open() {
        let waiting = state.withLock { state in
            state.isOpen = true
            defer { state.waiting = [] }
            return state.waiting
        }
        waiting.forEach { $0.resume() }
    }
}

final class FakeVideoCapture: VideoCapture, @unchecked Sendable {
    private let handler = HandlerSlot<VideoCaptureEvent>()
    let failsToStart: Bool
    private let name: String
    private let stops: StopLog?
    /// How long starting takes, as a real stream's or camera's start can.
    private let startTakes: Duration?
    /// Delivered as it starts, as ScreenCaptureKit sends a stream's first frame.
    private let firstFrame: VideoFrame?
    /// How long stopping takes, as a real stream's or camera's stop can.
    private let stopTakes: Duration?
    /// Holds the start until the test opens it.
    private let startGate: StartGate?
    /// Holds the stop until the test opens it.
    private let stopGate: StartGate?
    private let progressLock = OSAllocatedUnfairLock(initialState: SourceProgress())

    init(failsToStart: Bool = false, name: String = "video", stops: StopLog? = nil, startTakes: Duration? = nil,
         firstFrame: VideoFrame? = nil, stopTakes: Duration? = nil, startGate: StartGate? = nil, stopGate: StartGate? = nil) {
        self.failsToStart = failsToStart
        self.name = name
        self.stops = stops
        self.startTakes = startTakes
        self.firstFrame = firstFrame
        self.stopTakes = stopTakes
        self.startGate = startGate
        self.stopGate = stopGate
    }

    func start(deliver: @escaping @Sendable (VideoCaptureEvent) -> Void) async throws {
        progressLock.withLock { $0.startsBegun += 1 }
        defer { progressLock.withLock { $0.startsFinished += 1 } }
        if let startGate { await startGate.wait() }
        if let startTakes { await uncancellableWait(startTakes) }
        if failsToStart { throw CocoaError(.featureUnsupported) }
        handler.set(deliver)
        if let firstFrame { deliver(.frame(firstFrame)) }
    }

    func stop() async {
        progressLock.withLock { $0.stopsBegun += 1 }
        if let stopGate { await stopGate.wait() }
        if let stopTakes { try? await Task.sleep(for: stopTakes) }
        if handler.clear() { stops?.append(name) }
    }

    var progress: SourceProgress { progressLock.withLock { $0 } }

    /// Started and not stopped since: a real camera's light, or macOS's recording indicator for a screen, would be on.
    var isRunning: Bool { handler.isSet }

    func push(_ event: VideoCaptureEvent) { handler(event) }
}

final class FakeAudioCapture: AudioCapture, @unchecked Sendable {
    private let handler = HandlerSlot<AudioChunk>()
    private let name: String
    private let stops: StopLog?
    private let startTakes: Duration?
    private let stopTakes: Duration?
    /// Hold the start (or the stop) until the test opens the gate.
    private let startGate: StartGate?
    private let stopGate: StartGate?
    private let progressLock = OSAllocatedUnfairLock(initialState: SourceProgress())

    init(name: String = "audio", stops: StopLog? = nil, startTakes: Duration? = nil, stopTakes: Duration? = nil,
         startGate: StartGate? = nil, stopGate: StartGate? = nil) {
        self.name = name
        self.stops = stops
        self.startTakes = startTakes
        self.stopTakes = stopTakes
        self.startGate = startGate
        self.stopGate = stopGate
    }

    func start(deliver: @escaping @Sendable (AudioChunk) -> Void) async throws {
        progressLock.withLock { $0.startsBegun += 1 }
        defer { progressLock.withLock { $0.startsFinished += 1 } }
        if let startGate { await startGate.wait() }
        if let startTakes { await uncancellableWait(startTakes) }
        handler.set(deliver)
    }

    func stop() async {
        progressLock.withLock { $0.stopsBegun += 1 }
        if let stopGate { await stopGate.wait() }
        if let stopTakes { try? await Task.sleep(for: stopTakes) }
        if handler.clear() { stops?.append(name) }
    }

    var progress: SourceProgress { progressLock.withLock { $0 } }

    /// Started and not stopped since: macOS's indicator for recording sound would be on.
    var isRunning: Bool { handler.isSet }

    /// `frames` of a quiet tone at 48 kHz stereo, stamped `hostSeconds`.
    func push(frames: Int, at hostSeconds: Double, frequency: Double) {
        let start = Int(hostSeconds * 48_000)
        var samples = [Float](repeating: 0, count: frames * 2)
        for i in 0..<frames {
            let v = Float(sin(Double(start + i) * 2 * .pi * frequency / 48_000) * 0.2)
            samples[i * 2] = v
            samples[i * 2 + 1] = v
        }
        handler(AudioChunk(samples: samples, sampleRate: 48_000, channelCount: 2, hostTime: .seconds(hostSeconds)))
    }
}

private func solidFrame(_ size: PixelSize, at seconds: Double) -> VideoFrame {
    VideoFrame(pixelBuffer: WriterFixture.makeFrame(index: Int(seconds * 30), size: size), hostTime: .seconds(seconds))
}

@Suite("Recording session", .serialized)
struct RecordingSessionTests {
    @Test(arguments: RecordingMode.allCases)
    func aRecordingHasEveryFrameAndANamedTrackPerSource(mode: RecordingMode) async throws {
        let directory = try WriterFixture.makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let canvas = PixelSize(width: 320, height: 180)
        let camera = VideoSource(kind: .camera(CameraReference(uniqueID: "cam", name: "Camera")), frame: PixelRect(x: 200, y: 100, width: 100, height: 60), on: canvas)
        let mic = AudioSource(kind: .microphone(uniqueID: "mic"), name: "Microphone", volume: 0.5)
        var layout = RecordingLayout()
        layout.add(camera)
        layout.add(mic)

        let base = FakeVideoCapture(), cam = FakeVideoCapture()
        let game = FakeAudioCapture(), voice = FakeAudioCapture()
        let rig = CaptureRig(video: [.base: base, .source(camera.id): cam], audio: [.minecraft: game, .source(mic.id): voice], minimizedShowsNothing: false)
        await rig.start()

        let clock = ManualClock(100)
        let driver = ManualTickDriver()
        let options = RecordingOptions(frameRate: .fps30, mode: mode)
        let session = try RecordingSession(
            configuration: .init(layout: layout, options: options, canvas: canvas, baseName: "take", directory: directory),
            rig: rig, clock: clock, driver: driver)
        #expect(session.tracks.map(\.title) == ["Minecraft", "Microphone"])

        base.push(.frame(solidFrame(canvas, at: 100)))
        cam.push(.frame(solidFrame(PixelSize(width: 64, height: 36), at: 100)))
        try session.start()
        for i in 0..<60 {
            let now = 100 + Double(i) / 30
            game.push(frames: 1600, at: now, frequency: 440)
            voice.push(frames: 1600, at: now, frequency: 660)
            if i % 3 == 0 { base.push(.frame(solidFrame(canvas, at: now))) }
            clock.set(now + 0.001)
            #expect(await waitUntil { session.canAcceptFrame }, "the encoder took the last frame")
            driver.fire()
        }
        for i in 60..<70 {
            let now = 100 + Double(i) / 30
            game.push(frames: 1600, at: now, frequency: 440)
            voice.push(frames: 1600, at: now, frequency: 660)
        }
        let result = await session.stop()
        await rig.stop()

        #expect(result.stopReason == .finished)
        #expect(result.framesWritten + session.droppedFrames == 60)
        #expect(result.framesWritten > 40)
        let info = try await MovieInfo.load(try #require(result.files.first))
        #expect(info.videoSampleCount == result.framesWritten)
        #expect(info.audioTracks.map(\.title) == ["Mix", "Minecraft", "Microphone"])
        // AAC tracks count 1024-frame packets, not samples.
        let packets = info.audioTracks.map(\.sampleCount)
        #expect(packets.allSatisfy { abs($0 - packets[0]) <= 2 })
        #expect(abs(Double(packets[0] * 1024) / 48_000 - 2.0) < 0.1)
    }

    /// Timer Overlay's alarm on its own track (spec 5.4.1): synthetic buffers through an in-process feed, stamped
    /// in host ticks as the alarm's tap stamps them.
    private func recordWithAlarmFeed(wantsRecording: Bool, in directory: URL) async throws -> (RecordingSession, MovieInfo) {
        let canvas = PixelSize(width: 320, height: 180)
        let feed = InProcessAudio().feed(named: "Timer alarm")
        let base = FakeVideoCapture(), game = FakeAudioCapture()
        let rig = CaptureRig(
            video: [.base: base], audio: [.minecraft: game, .feed(feed.name): FeedCapture(feed: feed)], minimizedShowsNothing: false)
        await rig.start()
        let clock = ManualClock(100)
        let driver = ManualTickDriver()
        var options = RecordingOptions()
        options.frameRate = .fps30
        let session = try RecordingSession(
            configuration: .init(layout: RecordingLayout(), options: options, canvas: canvas, baseName: "alarm",
                                 directory: directory, feeds: wantsRecording ? [feed.name] : []),
            rig: rig, clock: clock, driver: driver)
        base.push(.frame(solidFrame(canvas, at: 100)))
        try session.start()
        func publishAlarm(at now: Double) {
            let start = Int(now * 48_000)
            let samples = (0..<1600).flatMap { i -> [Float] in
                let v = Float(sin(Double(start + i) * 2 * .pi * 880 / 48_000) * 0.3)
                return [v, v]
            }
            feed.publish(InProcessAudioBuffer(samples: samples, sampleRate: 48_000, channelCount: 2, hostTime: hostTicks(now)))
        }
        for i in 0..<30 {
            let now = 100 + Double(i) / 30
            game.push(frames: 1600, at: now, frequency: 440)
            publishAlarm(at: now)
            if i % 3 == 0 { base.push(.frame(solidFrame(canvas, at: now))) }
            clock.set(now + 0.001)
            #expect(await waitUntil { session.canAcceptFrame }, "the encoder took the last frame")
            driver.fire()
        }
        for i in 30..<40 {
            let now = 100 + Double(i) / 30
            game.push(frames: 1600, at: now, frequency: 440)
            publishAlarm(at: now)
        }
        let result = await session.stop()
        await rig.stop()
        #expect(!feed.hasListeners)
        return (session, try await MovieInfo.load(try #require(result.files.first)))
    }

    @Test func aFeedThatWantsRecordingIsANamedTrackAfterTheSources() async throws {
        let directory = try WriterFixture.makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, info) = try await recordWithAlarmFeed(wantsRecording: true, in: directory)
        #expect(session.tracks.map(\.title) == ["Minecraft", "Timer alarm"])
        #expect(session.tracks.last?.id == .feed("Timer alarm"))
        #expect(session.tracks.last?.volume == 1)
        #expect(info.audioTracks.map(\.title) == ["Mix", "Minecraft", "Timer alarm"])
        let packets = info.audioTracks.map(\.sampleCount)
        #expect(packets.allSatisfy { abs($0 - packets[0]) <= 2 })
        #expect(abs(Double(packets[0] * 1024) / 48_000 - 1.0) < 0.1)
    }

    @Test func aFeedThatDoesNotWantRecordingGetsNoTrack() async throws {
        let directory = try WriterFixture.makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (session, info) = try await recordWithAlarmFeed(wantsRecording: false, in: directory)
        #expect(session.tracks.map(\.title) == ["Minecraft"])
        #expect(info.audioTracks.map(\.title) == ["Mix", "Minecraft"])
    }

    @Test func aSilentLayoutWritesNoAudioTracks() async throws {
        let directory = try WriterFixture.makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let base = FakeVideoCapture()
        let rig = CaptureRig(video: [.base: base], audio: [:], minimizedShowsNothing: false)
        await rig.start()
        let clock = ManualClock(5)
        let driver = ManualTickDriver()
        var options = RecordingOptions()
        options.frameRate = .fps30
        let session = try RecordingSession(
            configuration: .init(layout: RecordingLayout(), options: options, canvas: PixelSize(width: 320, height: 180), baseName: "quiet", directory: directory),
            rig: rig, clock: clock, driver: driver)
        base.push(.frame(solidFrame(PixelSize(width: 320, height: 180), at: 5)))
        try session.start()
        for i in 0..<10 {
            clock.set(5 + Double(i) / 30 + 0.001)
            #expect(await waitUntil { session.canAcceptFrame }, "the encoder took the last frame")
            driver.fire()
        }
        let result = await session.stop()
        await rig.stop()
        let info = try await MovieInfo.load(try #require(result.files.first))
        #expect(info.audioTracks.isEmpty)
        #expect(info.videoSampleCount > 5)
    }
}

@Suite("Capture rig", .serialized)
struct CaptureRigTests {
    @Test func endedAndFailingSourcesAreReportedAndEmptied() async throws {
        let id = UUID()
        let window = FakeVideoCapture(), broken = FakeVideoCapture(failsToStart: true)
        let rig = CaptureRig(video: [.source(id): window, .base: broken], audio: [:], minimizedShowsNothing: false)
        await rig.start()
        window.push(.frame(solidFrame(PixelSize(width: 8, height: 8), at: 1)))
        #expect(rig.hub.snapshot().frames[.source(id)] != nil)
        window.push(.ended("The window closed."))
        #expect(rig.hub.snapshot().frames[.source(id)] == nil)
        await rig.stop()
        var events: [RigEvent] = []
        for await event in rig.events { events.append(event) }
        #expect(events.contains(.started(.source(id))))
        #expect(events.contains { if case .failedToStart(.base, _) = $0 { true } else { false } })
        #expect(events.contains(.ended(.source(id), "The window closed.")))
    }

    @Test func aMinimizedWindowCanShowNothing() async throws {
        let id = UUID()
        let window = FakeVideoCapture()
        let rig = CaptureRig(video: [.source(id): window], audio: [:], minimizedShowsNothing: true)
        await rig.start()
        window.push(.frame(solidFrame(PixelSize(width: 8, height: 8), at: 1)))
        window.push(.minimized(true))
        #expect(rig.hub.snapshot().frames[.source(id)] == nil)
        window.push(.minimized(false))
        #expect(rig.hub.snapshot().frames[.source(id)] != nil)
        await rig.stop()
    }

    /// The sources of a recording start together (spec 5.4.4): switching the tool on with its key waits for the
    /// slowest source, not for each in turn. Three pictures and two sounds are held at the start by a gate: every one
    /// has begun starting before any has finished, which one after another could never be (the second would wait for
    /// the first, which waits for the gate). No clock is read, so a busy Mac can't tip it.
    @Test func everySourceStartsAtOnce() async {
        let gate = StartGate()
        let pictures = (0..<3).map { _ in FakeVideoCapture(startGate: gate) }
        let sounds = (0..<2).map { _ in FakeAudioCapture(startGate: gate) }
        let rig = CaptureRig(
            video: [.base: pictures[0], .source(UUID()): pictures[1], .source(UUID()): pictures[2]],
            audio: [.minecraft: sounds[0], .source(UUID()): sounds[1]], minimizedShowsNothing: false)
        let starting = Task { await rig.start() }
        #expect(await waitUntil {
            pictures.allSatisfy { $0.progress.startsBegun == 1 } && sounds.allSatisfy { $0.progress.startsBegun == 1 }
        }, "every source began starting while the first was still held")
        #expect(pictures.allSatisfy { !$0.isRunning } && sounds.allSatisfy { !$0.isRunning })
        gate.open()
        await starting.value
        #expect(pictures.allSatisfy { $0.isRunning })
        #expect(sounds.allSatisfy { $0.isRunning })
        await rig.stop()
    }

    /// The stop ends every picture at once (spec 5.4.4: "stopping recording turns off the tool"): a camera that's slow
    /// to stop doesn't keep the screen's recording indicator on behind it. The three pictures' stops are held by a
    /// gate: all three have begun before any has finished, which one after another could never be. The sound keeps
    /// running for the recording's last samples.
    @Test func everyPictureStopsAtOnce() async {
        let gate = StartGate()
        let pictures = (0..<3).map { _ in FakeVideoCapture(stopGate: gate) }
        let sound = FakeAudioCapture()
        let rig = CaptureRig(
            video: [.base: pictures[0], .source(UUID()): pictures[1], .source(UUID()): pictures[2]],
            audio: [.minecraft: sound], minimizedShowsNothing: false)
        await rig.start()
        let stopping = Task { await rig.stopVideo() }
        #expect(await waitUntil { pictures.allSatisfy { $0.progress.stopsBegun == 1 } }, "every stop began while the first was still held")
        #expect(pictures.allSatisfy { $0.isRunning })
        gate.open()
        await stopping.value
        #expect(pictures.allSatisfy { !$0.isRunning })
        #expect(sound.isRunning)
        await rig.stop()
        #expect(!sound.isRunning)
    }

    /// The full stop ends the sounds at once too, once the pictures are off: all three stops begin before any ends.
    @Test func everySoundStopsAtOnce() async {
        let gate = StartGate()
        let sounds = (0..<3).map { _ in FakeAudioCapture(stopGate: gate) }
        let rig = CaptureRig(
            video: [.base: FakeVideoCapture()],
            audio: [.minecraft: sounds[0], .source(UUID()): sounds[1], .source(UUID()): sounds[2]], minimizedShowsNothing: false)
        await rig.start()
        let stopping = Task { await rig.stop() }
        #expect(await waitUntil { sounds.allSatisfy { $0.progress.stopsBegun == 1 } }, "every stop began while the first was still held")
        #expect(sounds.allSatisfy { $0.isRunning })
        gate.open()
        await stopping.value
        #expect(sounds.allSatisfy { !$0.isRunning })
    }

    /// A stop that comes while the sources start (a second press of the key, the tool switched off) leaves nothing
    /// running, even though each source finishes starting after the stop, as ScreenCaptureKit's stream, a camera and
    /// a process tap can. The fakes ignore a stop that comes before their start finished, as a source without its own
    /// guard would. A gate holds every start until the stop has come, so the order never depends on a timer.
    @Test func aStopWhileTheSourcesStartLeavesNothingRunning() async {
        let gate = StartGate()
        let pictures = [FakeVideoCapture(firstFrame: solidFrame(PixelSize(width: 8, height: 8), at: 1), startGate: gate),
                        FakeVideoCapture(startGate: gate)]
        let sounds = [FakeAudioCapture(startGate: gate), FakeAudioCapture(startGate: gate)]
        let rig = CaptureRig(
            video: [.base: pictures[0], .source(UUID()): pictures[1]],
            audio: [.minecraft: sounds[0], .source(UUID()): sounds[1]], minimizedShowsNothing: false)
        let starting = Task { await rig.start() }
        #expect(await waitUntil {
            pictures.allSatisfy { $0.progress.startsBegun == 1 } && sounds.allSatisfy { $0.progress.startsBegun == 1 }
        }, "every source is starting")
        await rig.stop()
        gate.open()
        await starting.value
        // The starts finished after the stop; the rig stopped each one as its start came back.
        #expect(pictures.allSatisfy { $0.progress.startsFinished == 1 } && sounds.allSatisfy { $0.progress.startsFinished == 1 })
        #expect(pictures.allSatisfy { !$0.isRunning })
        #expect(sounds.allSatisfy { !$0.isRunning })
        #expect(!rig.hasStarted(.base))
        #expect(rig.hub.snapshot().frames.isEmpty)
    }

    /// A rig that was stopped before it started starts nothing.
    @Test func aStoppedRigStartsNothing() async {
        let picture = FakeVideoCapture(), sound = FakeAudioCapture()
        let rig = CaptureRig(video: [.base: picture], audio: [.minecraft: sound], minimizedShowsNothing: false)
        await rig.stop()
        await rig.start()
        #expect(!picture.isRunning)
        #expect(!sound.isRunning)
        #expect(!rig.hasStarted(.base))
    }

    /// Pictures stopped while they start (a recording stopped at once) stay stopped; the sound runs on until the full
    /// stop.
    @Test func picturesStoppedWhileTheyStartStayStopped() async {
        let gate = StartGate()
        let picture = FakeVideoCapture(startGate: gate), sound = FakeAudioCapture()
        let rig = CaptureRig(video: [.base: picture], audio: [.minecraft: sound], minimizedShowsNothing: false)
        let starting = Task { await rig.start() }
        #expect(await waitUntil { picture.progress.startsBegun == 1 && sound.isRunning }, "the picture is starting, the sound runs")
        await rig.stopVideo()
        gate.open()
        await starting.value
        #expect(!picture.isRunning)
        #expect(sound.isRunning)
        await rig.stop()
        #expect(!sound.isRunning)
    }

    /// It knows which pictures are running: a start waits for Minecraft's first frame only when its capture started.
    @Test func itKnowsWhichPicturesStarted() async {
        let camera = SourceKey.source(UUID())
        let rig = CaptureRig(
            video: [.base: FakeVideoCapture(failsToStart: true), camera: FakeVideoCapture()], audio: [:],
            minimizedShowsNothing: false)
        #expect(!rig.hasStarted(.base) && !rig.hasStarted(camera))
        await rig.start()
        #expect(!rig.hasStarted(.base))
        #expect(rig.hasStarted(camera))
        await rig.stop()
    }
}
