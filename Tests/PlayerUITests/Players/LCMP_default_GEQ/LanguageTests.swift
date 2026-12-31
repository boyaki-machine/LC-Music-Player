#if os(macOS)
import AppKit
import SwiftUI
import Testing
import PlaybackCore
import LibraryCore
@testable import Localization
@testable import PlayerUI

@Suite(.serialized) @MainActor
struct LanguageTests {
    /// Notices are stored as text, so a change of the language writes them again or drops them.
    @Test func aLanguageChangeRewritesTheStoredNotices() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("lcmp-language-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let list = root.appendingPathComponent("list.m3u8")
        try Data("#EXTM3U\nmissing.mp3\n".utf8).write(to: list)
        let playback = PlaybackController(); defer { playback.close() }
        let library = LibraryController(playback: playback, store: JSONLibraryStore(url: root.appendingPathComponent("library.json")))
        library.restore()
        await LanguageSettings.$taskLanguage.withValue(.japanese) { await library.importM3U8(list) }
        #expect(library.message == "M3U8から1曲のリストを読み込みました。")
        #expect(library.unavailable.values.map { $0 } == ["ファイルが見つからないか、アクセスできません。"])
        LanguageSettings.$taskLanguage.withValue(.english) { library.languageChanged() }
        #expect(library.message == nil && library.error == nil)
        #expect(library.unavailable.values.map { $0 } == ["The file is missing or cannot be accessed."])
    }

    @Test func labelsFollowTheLanguage() {
        LanguageSettings.$taskLanguage.withValue(.english) {
            #expect(ExtensionSection.allCases.map(\.title) == ["Playlist", "Sources", "Display", "Settings"])
            #expect(PlaylistRowLabels.up("Song") == "Move Song up")
            #expect(PlaybackError.unsupportedFormat.localizedDescription.hasPrefix("This audio format"))
        }
        LanguageSettings.$taskLanguage.withValue(.japanese) {
            #expect(ExtensionSection.allCases.map(\.title) == ["リスト", "音源", "表示", "設定"])
            #expect(PlaylistRowLabels.up("曲") == "曲を上へ")
        }
    }
}
#endif
