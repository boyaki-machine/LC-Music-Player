import Testing
@testable import PlaybackCore

/// Gives the test its own output profile. A test that changes the profile would otherwise change the output
/// for the tests running beside it, whose sweeps then measure their tracks again.
struct OwnOutputProfileTrait: TestTrait, TestScoping {
    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        try await AudioEngineBackend.$outputProfiles.withValue(OutputProfiles()) { try await function() }
    }
}
extension Trait where Self == OwnOutputProfileTrait {
    static var ownOutputProfile: Self { Self() }
}

/// Runs the suites that play through the output one after another. A finished track leaves its engine in the
/// one place the next track takes it from, so a suite playing beside it would take or stop that engine.
struct ExclusiveOutputTrait: SuiteTrait, TestScoping {
    private actor Turn {
        private var taken = false
        private var waiting: [CheckedContinuation<Void, Never>] = []
        func take() async {
            guard taken else { taken = true; return }
            await withCheckedContinuation { waiting.append($0) }
        }
        func pass() {
            if waiting.isEmpty { taken = false } else { waiting.removeFirst().resume() }
        }
    }
    private static let turn = Turn()
    func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
        await Self.turn.take()
        let result: Result<Void, any Error>
        do { result = .success(try await function()) } catch { result = .failure(error) }
        await Self.turn.pass()
        try result.get()
    }
}
extension Trait where Self == ExclusiveOutputTrait {
    static var exclusiveOutput: Self { Self() }
}
