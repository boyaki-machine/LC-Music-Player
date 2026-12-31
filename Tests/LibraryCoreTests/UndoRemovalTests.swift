import Foundation
import Testing
import PlaybackCore
import PreprocessingCore
@testable import LibraryCore

/// Command-Z in the Mac app: the last removal, once.
@Suite(.serialized) @MainActor struct UndoRemovalTests {
    @MainActor private struct Model {
        let library: LibraryController
        let store: MemoryStore
        let list: UUID
        let backends: () -> [TestBackend]
        var entries: [PlaylistEntry] { library.playlist(list)?.entries ?? [] }
    }
    /// Four songs in one list, without preparation, so that nothing reaches the output.
    private func model(_ f: Fixture) async throws -> Model {
        var made: [TestBackend] = []
        let store = MemoryStore()
        let library = LibraryController(playback: PlaybackController(makeBackend: { _ in let b = TestBackend(); made.append(b); return b }),
                                        store: store, references: TestReferences(), preferences: MemoryPreferences(), random: SplitMix64(seed: 7))
        let list = try #require(library.document.currentPlaylistID)
        await library.importFiles(try ["a", "b", "c", "d"].map { try f.file("\($0).wav") }, into: list)
        return Model(library: library, store: store, list: list, backends: { made })
    }

    @Test func aRemovedEntryReturnsToItsPlaceOnceInOneSave() async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let m = try await model(f), before = m.library.document
        #expect(!m.library.undoRemoval())
        m.library.removeEntry(m.entries[1].id, from: m.list)
        #expect(m.entries.count == 3 && m.library.message != nil)
        #expect(m.library.undoRemoval())
        #expect(m.library.document == before && m.store.document == before)
        #expect(m.library.message == nil)
        // One level, and no redo.
        #expect(!m.library.undoRemoval())
        #expect(m.library.document == before)
    }

    @Test func onlyTheLastRemovalReturns() async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let m = try await model(f), ids = m.entries.map(\.id)
        m.library.removeEntry(ids[0], from: m.list)
        m.library.removeEntry(ids[2], from: m.list)
        // Removals that change nothing do not take its place.
        m.library.removeEntry(UUID(), from: m.list)
        m.library.excludeTracks([UUID()])
        #expect(m.library.undoRemoval())
        #expect(m.entries.map(\.id) == [ids[1], ids[2], ids[3]])
        #expect(!m.library.undoRemoval())
    }

    @Test func aDeletedPlaylistReturnsToItsPlaceWithTheCurrentSong() async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let m = try await model(f)
        let second = try #require(m.library.createPlaylist("二つ目")); _ = m.library.createPlaylist("三つ目")
        m.library.addTracks(m.entries.map(\.trackID), to: second)
        let entry = try #require(m.library.playlist(second)?.entries[2])
        m.library.selectEntry(entry.id, in: second)
        let before = m.library.document
        m.library.deletePlaylist(second)
        #expect(m.library.document.playlists.count == 2 && m.library.playback.state == .empty)
        #expect(m.library.undoRemoval())
        #expect(m.library.document == before)
        #expect(m.library.playback.state == .ready && m.library.currentEntry?.id == entry.id)
    }

    @Test func excludedSongsReturnToTheLibraryAndEveryList() async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let m = try await model(f), tracks = m.library.document.tracks.map(\.id)
        let second = try #require(m.library.createPlaylist("二つ目"))
        m.library.addTracks([tracks[1], tracks[0], tracks[1]], to: second)
        let before = m.library.document
        m.library.excludeTrack(tracks[1])
        #expect(m.library.undoRemoval() && m.library.document == before)
        m.library.excludeTracks([tracks[0], tracks[1], tracks[3]])
        #expect(m.library.document.tracks.count == 1)
        #expect(m.library.undoRemoval() && m.library.document == before)
    }

    @Test func excludedCopiesReturnAndTheirEntriesPlayThemAgain() async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let m = try await model(f)
        await m.library.importFiles([try f.file("Music/Blue/01 Song.wav"), try f.file("aac/Blue/01 Song.m4a")])
        let copies = m.library.document.tracks.suffix(2).map(\.id)
        let second = try #require(m.library.createPlaylist("二つ目"))
        m.library.addTracks([copies[1], m.entries[0].trackID], to: second)
        let before = m.library.document, moved = try #require(m.library.playlist(second)?.entries[0])
        m.library.excludeDuplicates([copies[1]])
        #expect(m.library.playlist(second)?.entries[0] == PlaylistEntry(id: moved.id, trackID: copies[0]))
        #expect(m.library.undoRemoval() && m.library.document == before)
        // The kept copy, chosen since, plays on in the entry that moved to it.
        m.library.excludeDuplicates([copies[1]])
        m.library.selectEntry(moved.id, in: second, autoPlay: true)
        #expect(m.library.undoRemoval())
        #expect(m.library.playback.state == .playing && m.library.currentTrack?.id == copies[0])
        #expect(m.library.track(copies[1]) != nil)
    }

    @Test(arguments: ["create", "rename", "add", "move", "import", "repair"])
    func theNextEditGivesTheUndoUp(_ edit: String) async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let m = try await model(f)
        m.library.removeEntry(m.entries[0].id, from: m.list)
        switch edit {
        case "create": _ = m.library.createPlaylist("新しいリスト")
        case "rename": m.library.renamePlaylist(m.list, name: "別の名前")
        case "add": m.library.addTracks([m.entries[0].trackID], to: m.list)
        case "move": m.library.moveEntry(m.entries[0].id, in: m.list, offset: 1)
        case "import": await m.library.importFiles([try f.file("e.wav")], into: m.list)
        default: m.library.repairTrack(m.entries[0].trackID, using: try f.file("repaired.wav"))
        }
        let after = m.library.document
        #expect(!m.library.undoRemoval() && m.library.document == after)
    }

    @Test func theRemovedCurrentSongReturnsWhereItWasWithoutPlaying() async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let m = try await model(f), entry = m.entries[1].id
        m.library.selectEntry(entry, in: m.list, autoPlay: true)
        m.backends().last?.currentTime = 4
        m.library.removeEntry(entry, from: m.list)
        #expect(m.library.playback.state == .empty)
        #expect(m.library.undoRemoval())
        #expect(m.library.currentEntry?.id == entry && m.library.playback.state == .ready)
        #expect(m.backends().last?.currentTime == 4 && m.backends().last?.playCount == 0)
    }

    /// With preparation, as in the app: the song is read ahead again, at the position it had.
    @Test func theRemovedCurrentSongIsReadAheadAgain() async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let library = LibraryController(playback: PlaybackController(fileAccess: NoFileAccess()), store: MemoryStore(), references: TestReferences(),
                                        preprocessingEnabled: true, preferences: MemoryPreferences(), preprocessor: AudioPreprocessor())
        defer { library.shutdown() }
        let list = try #require(library.document.currentPlaylistID)
        await library.importFiles([try audioFile(f.root, name: "a.wav", duration: 2)], into: list)
        let entry = try #require(library.playlist(list)?.entries.first).id
        library.selectEntry(entry, in: list)
        try await waitUntil { !library.isPreparing && library.playback.state == .ready }
        library.seek(to: 1.5)
        library.removeEntry(entry, from: list)
        #expect(library.playback.state == .empty)
        #expect(library.undoRemoval())
        try await waitUntil { !library.isPreparing && library.playback.state == .ready }
        #expect(library.currentEntry?.id == entry && abs(library.playback.currentTime - 1.5) < 0.001)
    }

    @Test func anotherSongChosenSincePlaysOn() async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let m = try await model(f), ids = m.entries.map(\.id)
        m.library.selectEntry(ids[1], in: m.list, autoPlay: true)
        m.library.removeEntry(ids[1], from: m.list)
        m.library.selectEntry(ids[3], in: m.list, autoPlay: true)
        let playing = m.backends().count
        #expect(m.library.undoRemoval())
        #expect(m.entries.map(\.id) == ids)
        #expect(m.library.currentEntry?.id == ids[3] && m.library.playback.state == .playing && m.backends().count == playing)
    }

    @Test func theShuffleCycleReturnsUnlessItMovedOn() async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let m = try await model(f), ids = m.entries.map(\.id)
        m.library.selectEntry(ids[0], in: m.list)
        m.library.setShufflesPlayback(true)
        m.library.selectEntry(ids[1], in: m.list); m.library.selectEntry(ids[2], in: m.list)
        #expect(m.library.shufflePlayed == [ids[0], ids[1], ids[2]])
        m.library.removeEntry(ids[1], from: m.list)
        #expect(m.library.undoRemoval() && m.library.shufflePlayed == [ids[0], ids[1], ids[2]])
        // Moved on: what was played since stays, and the song counts as not played.
        m.library.removeEntry(ids[1], from: m.list)
        m.library.selectEntry(ids[3], in: m.list)
        #expect(m.library.undoRemoval() && m.library.shufflePlayed == [ids[0], ids[2], ids[3]])
        // A new cycle since the removal is not replaced by the old one.
        m.library.removeEntry(ids[0], from: m.list)
        m.library.setShufflesPlayback(false)
        #expect(m.library.undoRemoval() && m.library.document.shuffleCycles == nil)
    }

    @Test func aFailedSaveKeepsTheUndo() async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let m = try await model(f), before = m.library.document
        m.library.removeEntry(m.entries[2].id, from: m.list)
        m.store.fail = true
        #expect(!m.library.undoRemoval() && m.entries.count == 3 && m.library.error != nil)
        _ = m.library.createPlaylist("保存できない")
        m.store.fail = false
        #expect(m.library.undoRemoval() && m.library.document == before)
    }

    @Test func aMissingSongKeepsItsMark() async throws {
        let f = try Fixture(); defer { f.cleanup() }
        let m = try await model(f), track = m.entries[1].trackID
        try FileManager.default.removeItem(at: f.root.appendingPathComponent("b.wav"))
        await m.library.refreshAvailability()?.value
        #expect(m.library.unavailable[track] != nil)
        m.library.excludeTrack(track)
        #expect(m.library.undoRemoval() && m.library.unavailable[track] != nil)
    }
}
