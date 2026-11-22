import AVFAudio
import Foundation
import Testing
@testable import PlaybackCore
import PreprocessingCore

/// Offline rendering checks the feeder without an output device.
@Suite struct PCMFeederTests {
    @Test(arguments: ["gapless-vbr-44k-stereo.mp3", "tone-96k-24bit.flac", "gapless-vbr-44k-stereo.wav"])
    func everyFrameIsPlayedOnceInOrderAndTheEndIsReported(_ name: String) async throws {
        let url = try #require(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        let reference = try AudioDecoderFactory.open(url)
        defer { try? reference.close() }
        let format = reference.processingFormat, frames = AVAudioFrameCount(reference.length)
        let expected = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        try reference.decode(into: expected, length: frames)

        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 4096)
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        let ended = Signal()
        let feeder = PCMFeeder(decoder: try AudioDecoderFactory.open(url), player: player, endCallback: .dataRendered,
                               finished: { ended.set() }, failed: { Issue.record($0) })
        defer { feeder.cancel(); player.stop(); engine.stop(); feeder.close() }
        try feeder.prime()
        try engine.start()
        player.play()

        let rendered = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames + 4096))
        let chunk = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
        var total: AVAudioFramePosition = 0
        while total < AVAudioFramePosition(frames) {
            let count = min(4096, AVAudioFramePosition(frames) - total)
            // Refills are asynchronous; render only frames that are already scheduled.
            let deadline = ContinuousClock.now + .seconds(5)
            while feeder.scheduledFrames < total + count, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
            #expect(!ended.value)
            #expect(try engine.renderOffline(AVAudioFrameCount(count), to: chunk) == .success)
            for channel in 0..<Int(format.channelCount) {
                memcpy(rendered.floatChannelData![channel].advanced(by: Int(total)), chunk.floatChannelData![channel], Int(chunk.frameLength) * 4)
            }
            total += AVAudioFramePosition(chunk.frameLength)
        }
        #expect(feeder.scheduledFrames == AVAudioFramePosition(frames))
        for channel in 0..<Int(format.channelCount) {
            let a = UnsafeBufferPointer(start: expected.floatChannelData![channel], count: Int(frames))
            let b = UnsafeBufferPointer(start: rendered.floatChannelData![channel], count: Int(frames))
            #expect(Array(a) == Array(b), "\(name) channel \(channel)")
        }
        // The end is reported once the last buffer has been rendered, never before.
        let deadline = ContinuousClock.now + .seconds(5)
        while !ended.value, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(ended.value)
    }

    /// About two seconds are scheduled ahead of the output, so a delay of the feeder's queue around
    /// locking the screen does not empty the player.
    @Test func theLookAheadHoldsAboutTwoSeconds() async throws {
        let decoder = SilentDecoder(seconds: 10, delay: 0)
        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        try engine.enableManualRenderingMode(.offline, format: decoder.processingFormat, maximumFrameCount: 4096)
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: decoder.processingFormat)
        let feeder = PCMFeeder(decoder: decoder, player: player, finished: {}, failed: { Issue.record($0) })
        defer { feeder.cancel(); player.stop(); engine.stop(); feeder.close() }
        try feeder.prime()
        let target = AVAudioFramePosition(1.9 * decoder.processingFormat.sampleRate)
        let deadline = ContinuousClock.now + .seconds(5)
        while feeder.scheduledFrames < target, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(1)) }
        #expect(feeder.scheduledFrames >= target)
        try await Task.sleep(for: .milliseconds(50))
        // Bounded: no more than the buffers it owns.
        #expect(Double(feeder.scheduledFrames) / decoder.processingFormat.sampleRate <= 2.0 + 1e-9)
    }

    /// A start or a seek waits only for the first buffers; the rest of the look-ahead follows.
    @Test func primingDecodesOnlyTheFirstBuffers() async throws {
        let decoder = SilentDecoder(seconds: 10, delay: 0.04)
        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        try engine.enableManualRenderingMode(.offline, format: decoder.processingFormat, maximumFrameCount: 4096)
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: decoder.processingFormat)
        let feeder = PCMFeeder(decoder: decoder, player: player, finished: {}, failed: { Issue.record($0) })
        defer { feeder.cancel(); player.stop(); engine.stop(); feeder.close() }
        let started = ContinuousClock.now
        try feeder.prime()
        let primed = started.duration(to: .now)
        #expect(decoder.decodes >= PCMFeeder.primedCount)
        // Four decodes of 40ms; all ten would take 400ms.
        #expect(primed < .milliseconds(300), "prime took \(primed)")
        let deadline = ContinuousClock.now + .seconds(5)
        while decoder.decodes < PCMFeeder.bufferCount, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
        #expect(decoder.decodes == PCMFeeder.bufferCount)
    }
}

/// Zeros at 48kHz stereo, each decode taking `delay` seconds.
private final class SilentDecoder: PCMDecoding, @unchecked Sendable {
    let processingFormat = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    let length: AVAudioFramePosition
    private(set) var position: AVAudioFramePosition = 0
    let supportsSeeking = true
    private(set) var isOpen = true
    private let delay: TimeInterval
    private let lock = NSLock()
    private var count = 0
    var decodes: Int { lock.withLock { count } }
    init(seconds: Double, delay: TimeInterval) { length = AVAudioFramePosition(seconds * 48000); self.delay = delay }
    func decode(into buffer: AVAudioPCMBuffer, length requested: AVAudioFrameCount) throws {
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        let frames = AVAudioFrameCount(min(AVAudioFramePosition(min(requested, buffer.frameCapacity)), length - position))
        for channel in 0..<2 { memset(buffer.floatChannelData![channel], 0, Int(frames) * 4) }
        buffer.frameLength = frames
        position += AVAudioFramePosition(frames)
        lock.withLock { count += 1 }
    }
    func seek(to frame: AVAudioFramePosition) throws { position = frame }
    func close() throws { isOpen = false }
}

private final class Signal: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func set() { lock.withLock { flag = true } }
    var value: Bool { lock.withLock { flag } }
}
