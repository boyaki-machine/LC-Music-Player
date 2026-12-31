import Foundation
@testable import AnalysisCore
@testable import VisualizationKit

/// An analysis frame whose sound is heard about now, for the tests on both systems.
func frame(levels: [Float], generation: UUID = UUID(), sequence: UInt64 = 1, bandDBFS: [Float]? = nil) -> AnalysisFrame {
    let now = VisualizationClock.now()
    return AnalysisFrame(generation: generation, sequence: sequence,
        timing: AnalysisTiming(windowStartSample: 0, windowFrameCount: 2048, sampleRate: 48000,
            windowCenterHostTime: now - 0.02, estimatedOutputLatency: 0.01, appliedAudioDelay: 0, producedHostTime: now),
        bandEdgesHz: (0...16).map { 20 * pow(1000, Double($0) / 16) }, bandDBFS: bandDBFS ?? levels.map { $0 * 100 - 100 },
        levels: levels, leftRMS: 0.2, rightRMS: 0.2, leftPeak: 0.3, rightPeak: 0.3,
        droppedBuffers: 0, queuedBufferHighWatermark: 1, computationSeconds: 0.001)
}
