import Foundation
import Testing
@testable import AudioProcessingCore

/// A crafted or damaged float file may hold samples of any size. The analyses of a whole track take
/// them as silence, instead of overflowing in their spectra and failing to round the result.
@Suite struct DamagedSampleTests {
    /// 12 seconds of a sung note over a click every half second.
    private func song() -> [Float] {
        (0..<12 * 44100).map { i in
            let t = Double(i) / 44100
            let voice = (1...8).reduce(0.0) { $0 + sin(2 * .pi * 220 * Double($1) * t) / Double($1) }
            return Float(0.1 * voice + (i % 22050 < 400 ? 0.5 * sin(2 * .pi * 100 * t) : 0))
        }
    }
    @Test(arguments: [Float.nan, .infinity, 1e10, 1e19, 1e30, -.greatestFiniteMagnitude], [1, 20_000])
    func samplesOfAnySizeGiveMaps(_ bad: Float, _ length: Int) throws {
        var samples = song()
        for start in stride(from: 100_000, to: 400_000, by: 90_000) { for i in start..<start + length { samples[i] = bad } }
        let beats = try BeatDetector.standard(sampleRate: 44100), vocals = try VocalAnalyzer.standard(sampleRate: 44100)
        try samples.withUnsafeBufferPointer { all in
            for start in stride(from: 0, to: all.count, by: 8192) {
                let left = all.baseAddress! + start, frames = min(8192, all.count - start)
                try beats.consume(left: left, right: left, frames: frames)
                try vocals.consume(left: left, right: left, frames: frames)
            }
        }
        let map = TrackMap(beats: try beats.finish(), vocals: try vocals.finish())
        #expect(map.beats.durationMilliseconds == 12_000 && map.vocals.durationMilliseconds == 12_000)
        // The undamaged part is still followed.
        #expect(map.beats.beats.count > 10)
        #expect(map.vocals.mouth.contains { $0 > 0 })
    }
}
