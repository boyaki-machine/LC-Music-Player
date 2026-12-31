import AnalysisCore
import Foundation
import Observation
import VisualizationKit

/// One UI clock per visible visualization, independent of the audio callback.
@Observable @MainActor
public final class VisualizationDriver {
    public private(set) var snapshot = SpectrumSnapshot()
    public private(set) var drawTime = 0.0
    /// `snapshot.waitingForData` on its own, set only when it changes: views that show only the
    /// waiting message are not invalidated by every frame.
    public private(set) var waitingForData = false
    @ObservationIgnored public private(set) var presentation = SpectrumPresentation()
    @ObservationIgnored public private(set) var activity: VisualizationActivity = .inactive
    @ObservationIgnored public private(set) var isVisible = false
    @ObservationIgnored private let ticker = FrameTicker()
    /// When the lamp test started; it runs while visible, whether or not anything plays.
    @ObservationIgnored private var lampTestStart: Double?
    public var isRunning: Bool { ticker.isRunning }
    var isTestingLamps: Bool { lampTestStart != nil }

    public init() {}

    public func synchronize(activity next: VisualizationActivity, visible: Bool) {
        let old = activity
        let wasVisible = isVisible
        activity = next; isVisible = visible
        if !visible { lampTestStart = nil }
        guard visible, next != .inactive else { reset(); return }
        if next == .playing && (old != .playing || !wasVisible) { presentation.begin(now: VisualizationClock.now()) }
        if next == .paused && old != .paused { presentation.pause() }
        publish()
        updateTicker()
    }

    public func reset() {
        ticker.stop()
        presentation.reset(); snapshot = presentation.snapshot; drawTime = VisualizationClock.now()
        updateWaiting()
        if isVisible, activity == .playing { presentation.begin(now: drawTime); updateTicker() }
        else if isTestingLamps { publish(); updateTicker() }
    }

    func startLampTest(at start: Double = VisualizationClock.now()) {
        guard isVisible else { return }
        lampTestStart = start
        publish()
        updateTicker()
    }

    func endLampTest() {
        guard isTestingLamps else { return }
        lampTestStart = nil
        publish()
        updateTicker()
    }

    public func receive(_ frame: AnalysisFrame) {
        guard isVisible, activity == .playing else { return }
        _ = presentation.receive(SpectrumSample(defaultGEQFrame: frame), now: VisualizationClock.now())
        publish()
        updateTicker()
    }

    private func publish() {
        let now = VisualizationClock.now()
        let previousCount = presentation.adoptionCount
        presentation.tick(now: now, playing: activity == .playing)
        var next = presentation.snapshot
        if let start = lampTestStart {
            next.pattern = LCMPDefaultGEQLampTest.pattern(at: now - start)
            if next.pattern == nil { lampTestStart = nil } else { next.waitingForData = false }
        }
        if previousCount != presentation.adoptionCount || snapshot != next || presentation.hasAfterglow(at: now) {
            drawTime = now
            snapshot = next
        }
        updateWaiting()
    }

    private func updateWaiting() {
        if waitingForData != snapshot.waitingForData { waitingForData = snapshot.waitingForData }
    }

    private func updateTicker() {
        guard needsClock(at: VisualizationClock.now()) else { ticker.stop(); return }
        ticker.start { [weak self] in
            guard let self else { return false }
            publish()
            return needsClock(at: drawTime)
        }
    }

    private func needsClock(at now: Double) -> Bool {
        isVisible && (activity == .playing || isTestingLamps || presentation.hasAfterglow(at: now))
    }
}
