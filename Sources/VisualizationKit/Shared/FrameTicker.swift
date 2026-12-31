import Foundation
import Observation

/// The 30Hz clock of a visualization. It runs only while its driver has something to move, so a hidden
/// or finished visualization costs nothing.
@MainActor public final class FrameTicker {
    private static let interval = Duration.milliseconds(33)
    private var task: Task<Void, Never>?
    public var isRunning: Bool { task != nil }

    public init() {}
    deinit { task?.cancel() }

    /// Calls `step` every frame until it returns false or `stop()` is called. Does nothing while running.
    public func start(_ step: @escaping @MainActor () -> Bool) {
        guard task == nil else { return }
        task = Task { @MainActor [weak self] in
            while true {
                do { try await Task.sleep(for: Self.interval) } catch { return }
                // `stop()` cancels on this actor, also from within a step: a stopped clock takes no further step
                // and leaves alone the one that may have been started in its place.
                guard !Task.isCancelled else { return }
                let goesOn = step()
                guard !Task.isCancelled else { return }
                if !goesOn { self?.task = nil; return }
            }
        }
    }

    public func stop() { task?.cancel(); task = nil }
}

/// Lets a view that draws by itself (a Metal layer) follow its driver's frames, so that a new frame
/// redraws only that layer without updating SwiftUI.
@MainActor public final class FrameFollower<Driver: AnyObject & Sendable> {
    private var driver: Driver?
    /// Changes when the followed driver changes, so a pending observation of the old one is dropped.
    private var generation = 0
    private let read: @MainActor (Driver) -> Void
    private let redraw: @MainActor () -> Void

    /// `read` takes what the drawing needs from the driver; it is called again, followed by `redraw`,
    /// whenever one of the values it read has changed.
    public init(read: @escaping @MainActor (Driver) -> Void, redraw: @escaping @MainActor () -> Void) {
        self.read = read; self.redraw = redraw
    }

    /// Starts following `next` and draws it at once; nil stops following. False when nothing changed.
    @discardableResult public func follow(_ next: Driver?) -> Bool {
        guard next !== driver else { return false }
        driver = next; generation &+= 1
        observe(generation)
        return true
    }

    private func observe(_ id: Int) {
        guard id == generation, let driver else { return }
        withObservationTracking { read(driver) } onChange: { [weak self] in
            // Called before the new value is stored, and a driver sets the values of one frame
            // together: read them on the main actor's next turn.
            Task { @MainActor [weak self] in self?.observe(id) }
        }
        redraw()
    }
}
