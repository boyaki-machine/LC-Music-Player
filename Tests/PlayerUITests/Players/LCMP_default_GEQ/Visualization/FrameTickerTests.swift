import Foundation
import Testing
@testable import PlayerUI
import AnalysisCore
import VisualizationKit

@Suite @MainActor struct FrameTickerTests {
    @Test func runsUntilAStepEndsItAndCanStartAgain() async throws {
        let ticker = FrameTicker()
        var steps = 0
        ticker.start { steps += 1; return steps < 3 }
        ticker.start { Issue.record("a running clock takes no second step function"); return false }
        #expect(ticker.isRunning)
        try await waitUntil { !ticker.isRunning }
        #expect(steps == 3)
        ticker.start { steps += 1; return false }
        try await waitUntil { !ticker.isRunning }
        #expect(steps == 4)
    }
    /// A step may stop the clock and start another, as a driver does when it is reset while it draws.
    @Test func aStepThatRestartsTheClockLeavesOnlyTheNewOne() async throws {
        let ticker = FrameTicker()
        var old = 0, new = 0
        ticker.start {
            old += 1
            ticker.stop()
            ticker.start { new += 1; return new < 3 }
            return false
        }
        try await waitUntil { new == 3 && !ticker.isRunning }
        #expect(old == 1)
    }
    @Test func aStoppedClockTakesNoStep() async throws {
        let ticker = FrameTicker()
        ticker.start { Issue.record("stepped after stop"); return false }
        ticker.stop()
        #expect(!ticker.isRunning)
        try await Task.sleep(for: .milliseconds(80))
    }
    @Test func aFrameIsShownWhenItsSoundIsHeardOrAtOnce() {
        let sound = frame(levels: Array(repeating: 0, count: 16))
        let heard = sound.timing.estimatedPresentationHostTime!
        for now in [heard - 0.1, heard + 1] { #expect(sound.showTime(now: now) == heard) }
        for now in [heard - 2.1, heard + 2.1] { #expect(sound.showTime(now: now) == now) }
    }
}
