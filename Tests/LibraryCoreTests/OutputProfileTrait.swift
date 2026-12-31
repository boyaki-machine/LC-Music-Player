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
