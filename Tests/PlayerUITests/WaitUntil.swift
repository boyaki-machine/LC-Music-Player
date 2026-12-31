import Foundation
import Testing

/// Waits for a condition instead of a fixed time: beside other suites the main actor can be busy for seconds,
/// and the app's own timers and view updates wait with it. The limit only ends a failing wait.
@MainActor func waitUntil(sourceLocation: SourceLocation = #_sourceLocation, _ condition: () throws -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(30)
    while try !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
    #expect(try condition(), sourceLocation: sourceLocation)
}
