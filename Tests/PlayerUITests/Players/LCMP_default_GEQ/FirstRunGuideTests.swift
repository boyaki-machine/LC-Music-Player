import Foundation
import Testing
import LibraryCore
@testable import Localization
@testable import PlayerUI

@Suite @MainActor struct FirstRunGuideTests {
    typealias Step = FirstRunGuide.Step
    typealias Facts = FirstRunGuide.Facts
    private let preferences = MemoryPreferences()
    private func guide() -> FirstRunGuide { FirstRunGuide(preferences: preferences, noticeDuration: .seconds(60)) }
    private func started(hasSongs: Bool = false) -> FirstRunGuide { let guide = guide(); guide.start(hasSongs: hasSongs, libraryLoaded: true); return guide }
    /// A guide at `step`, as a launch after closing the app there.
    private func guide(at step: Step, replay: Bool = false) -> FirstRunGuide {
        preferences.set((replay ? "replay-" : "") + "\(step.rawValue)", forKey: FirstRunGuide.preferenceKey)
        return started(hasSongs: replay)
    }

    // MARK: When it appears

    @Test func appearsOnlyForAnEmptyLibraryThatWasRead() {
        let unreadable = guide()
        unreadable.start(hasSongs: false, libraryLoaded: false)
        #expect(unreadable.step == nil && preferences.object(forKey: FirstRunGuide.preferenceKey) == nil, "The next launch may still show it.")
        #expect(started().step == .welcome)
    }
    @Test func someoneWithSongsNeverMeetsItEvenAfterRemovingThem() {
        #expect(started(hasSongs: true).step == nil)
        #expect(started(hasSongs: false).step == nil)
    }
    @Test func skippingOrFinishingKeepsItAwayAndSkippingTellsWhereItIs() {
        let skipped = started(); skipped.skip()
        #expect(skipped.step == nil && skipped.notice == .skipped)
        #expect(started().step == nil)
        let finished = guide(at: .finished); finished.next()
        #expect(finished.step == nil && finished.notice == nil)
        #expect(started().step == nil)
    }
    @Test func theNextLaunchContinuesFromTheSameStep() {
        let first = started(); first.next()
        #expect(first.step == .source)
        #expect(started().step == .source)
        let later = started(); later.explainsNoSongs = true; later.continueLater()
        #expect(later.step == nil && !later.explainsNoSongs && later.notice == .later)
        #expect(started().step == .source)
    }
    @Test func aDamagedStoredValueShowsNothing() {
        for value in ["", "9", "-1", "replay-", "x"] {
            preferences.set(value, forKey: FirstRunGuide.preferenceKey)
            #expect(started().step == nil, "\(value)")
        }
    }

    // MARK: Moving on

    @Test func eachOperationMovesOn() {
        let guide = started(); guide.next()
        guide.update(from: Facts(), to: Facts())
        #expect(guide.step == .source)
        guide.update(from: Facts(), to: Facts(songs: 3))
        #expect(guide.step == .playlist)
        guide.update(from: Facts(songs: 3), to: Facts(songs: 3, entries: 2))
        #expect(guide.step == .play)
        guide.update(from: Facts(songs: 3, entries: 2), to: Facts(songs: 3, entries: 2, isPlaying: true))
        #expect(guide.step == .seek)
        guide.update(from: Facts(isPlaying: true), to: Facts(isPlaying: true, seekVisible: true))
        #expect(guide.step == .design)
        guide.designChosen()
        #expect(guide.step == .finished)
        guide.next()
        #expect(guide.step == nil)
    }
    @Test func songsChosenStraightIntoAPlaylistCompleteTwoSteps() {
        let first = guide(at: .source)
        first.update(from: Facts(), to: Facts(songs: 2, entries: 2))
        #expect(first.step == .play)
        let replay = guide(at: .source, replay: true)
        replay.update(from: Facts(songs: 5, entries: 5), to: Facts(songs: 7, entries: 7))
        #expect(replay.step == .play)
    }
    @Test func aSeekBarAlreadyShownOrADesignBeforeItsStepDoesNotCount() {
        let guide = guide(at: .seek)
        guide.update(from: Facts(seekVisible: true), to: Facts(seekVisible: true))
        guide.designChosen()
        #expect(guide.step == .seek)
    }
    @Test func aReplayWaitsForTheOperationOrNext() {
        preferences.set("finished", forKey: FirstRunGuide.preferenceKey)
        let guide = started(hasSongs: true)
        guide.restart(hasSongs: true)
        #expect(guide.step == .welcome && guide.isReplay)
        guide.next()
        let same = Facts(songs: 4, entries: 4, isPlaying: true)
        guide.update(from: same, to: same)
        #expect(guide.step == .source, "What was done before does not count.")
        // Closed half way, it continues as a replay.
        let relaunched = started(hasSongs: true)
        #expect(relaunched.step == .source && relaunched.isReplay)
        relaunched.next(); relaunched.next()
        relaunched.update(from: same, to: same)
        #expect(relaunched.step == .play)
        relaunched.update(from: Facts(), to: Facts(isPlaying: true))
        #expect(relaunched.step == .seek)
        relaunched.skip()
        #expect(relaunched.step == nil && relaunched.notice == nil && !relaunched.isReplay)
        #expect(started(hasSongs: true).step == nil)
    }
    @Test func aRestartWithoutSongsIsAFirstTime() {
        preferences.set("finished", forKey: FirstRunGuide.preferenceKey)
        let guide = started(); guide.restart(hasSongs: false)
        #expect(guide.step == .welcome && !guide.isReplay)
    }

    // MARK: What it says and where it points

    private func contexts() -> [GuideCue.Context] {
        var all: [GuideCue.Context] = []
        for visible in [false, true] { for section in ExtensionSection.allCases { for page in [GuideScreen.Page.list, .add, .other] {
            for choice in [false, true] { for open in [false, true] { for current in [false, true] { for playing in [false, true] { for replay in [false, true] {
                all.append(.init(extensionVisible: visible, section: section, screen: GuideScreen(page: page, listName: "Morning", hasChoice: choice, hasOpenGroup: open),
                                 hasCurrentEntry: current, isPlaying: playing, isReplay: replay))
            } } } } }
        } } }
        return all
    }
    /// The words that name each place. A sentence that speaks of one place must not frame another.
    private let names: [GuideTarget: String] = [.playlistTab: "Open “Playlist”", .sourceTab: "Open “Sources”", .displayTab: "Open “Display”",
        .menu: "button on the far right", .register: "Choose your songs", .addSongs: "Add songs to", .choices: "you want to hear", .firstGroup: "album or folder",
        .addChosen: "add them", .playThisList: "Play This List", .designs: "Choose a design", .animation: "seek bar"]
    @Test func theSentenceAndTheFrameAlwaysAgree() throws {
        try LanguageSettings.$taskLanguage.withValue(.english) {
            for step in Step.allCases where step.number != nil { for context in contexts() {
                let cue = GuideCue.cue(for: step, in: context), target = try #require(cue.target)
                if target == .play { #expect(cue.text.contains("button")) } else {
                    let name = try #require(names[target])
                    #expect(cue.text.range(of: name, options: .caseInsensitive) != nil, "\(step): \(cue)")
                }
                // The place can be on screen: in the player, a tab, or the open page.
                #expect(target.isInPlayer || context.extensionVisible)
                switch target {
                case .register: #expect(context.section == .source)
                case .addSongs, .playThisList: #expect(context.section == .playlist && context.screen.page == .list)
                case .choices, .firstGroup, .addChosen: #expect(context.section == .playlist && context.screen.page == .add)
                case .designs: #expect(context.section == .visualization)
                default: break
                }
            } }
        }
    }
    /// Right after registering, the listener is still on the source tab, which has groups of its own.
    @Test func afterRegisteringItPointsAtThePlaylistTab() {
        let context = GuideCue.Context(extensionVisible: true, section: .source, screen: GuideScreen(listName: "ひと息", hasOpenGroup: true))
        let cue = LanguageSettings.$taskLanguage.withValue(.japanese) { GuideCue.cue(for: .playlist, in: context) }
        #expect(cue == GuideCue(text: "登録できました。次は「リスト」を開きます。", target: .playlistTab))
    }
    @Test func theRealPlaylistNameIsUsedInBothLanguages() {
        let context = GuideCue.Context(extensionVisible: true, screen: GuideScreen(listName: "Breather"))
        for (language, start) in [(AppLanguage.japanese, "最初のリスト「Breather」"), (.english, "Add songs to your first playlist, “Breather”")] {
            LanguageSettings.$taskLanguage.withValue(language) { #expect(GuideCue.cue(for: .playlist, in: context).text.hasPrefix(start)) }
        }
        let none = GuideCue.cue(for: .playlist, in: .init(extensionVisible: true, screen: GuideScreen(listName: nil)))
        #expect(none.target == nil, "There is no list to add to.")
    }
}

#if os(macOS)
import AppKit
import SwiftUI
import PlaybackCore

@Suite(.serialized) @MainActor struct GuideOverlayTests {
    /// The narrowest animations: the Mac's window and an iPhone SE's card, both 144pt high.
    @Test(arguments: [AppLanguage.japanese, .english]) func everyPanelFitsTheAnimation(language: AppLanguage) {
        LanguageSettings.$taskLanguage.withValue(language) {
            let screens = [GuideScreen(listName: "Breather"), GuideScreen(page: .add, listName: "Breather"), GuideScreen(page: .add, hasChoice: true), GuideScreen(page: .add, hasOpenGroup: true)]
            for replay in [false, true] { for step in FirstRunGuide.Step.allCases { for screen in screens { for visible in [false, true] { for section in ExtensionSection.allCases {
                let cue = GuideCue.cue(for: step, in: .init(extensionVisible: visible, section: section, screen: screen, isReplay: replay))
                expectFit(step, cue.text, replay: replay, noSongs: false)
            } } } } }
            expectFit(.source, "", replay: false, noSongs: true)
        }
    }
    private func expectFit(_ step: FirstRunGuide.Step, _ text: String, replay: Bool, noSongs: Bool) {
        let preferences = MemoryPreferences()
        preferences.set((replay ? "replay-" : "") + "\(step.rawValue)", forKey: FirstRunGuide.preferenceKey)
        let guide = FirstRunGuide(preferences: preferences); guide.start(hasSongs: replay, libraryLoaded: true); guide.explainsNoSongs = noSongs
        let host = NSHostingView(rootView: GuidePanel(guide: guide, step: step, text: text, offersNoSongs: step == .source).frame(width: 339))
        #expect(host.fittingSize.height <= 134, "\(step) \(text)")
        // Nothing asks for more than the width it is given.
        #expect(host.fittingSize.width == 339)
    }

    /// The first group is open only while the guide asks for it, and can be closed by hand.
    @Test func theAddScreenOpensItsFirstGroup() async {
        let tracks = ["Alpha/1", "Alpha/2", "Beta/1", "Beta/2"].map { LibraryTrack(name: $0, reference: TrackReference(bookmark: nil, lastKnownURL: URL(fileURLWithPath: "/Music/\($0).wav")), registration: .folder) }
        for opens in [false, true] {
            var shown: Set<String> = [], open: Bool?
            let host = NSHostingView(rootView: SourceFolderSections(tracks: tracks, opensFirst: opens, openChanged: { open = $0 }) { track in
                Text(track.name).onAppear { shown.insert(track.name) }
            }.frame(width: 320, height: 300))
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 320, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host; host.layoutSubtreeIfNeeded()
            for _ in 0..<50 where open == nil { try? await Task.sleep(for: .milliseconds(10)) }
            #expect(open == opens)
            #expect(shown == (opens ? ["Alpha/1", "Alpha/2"] : []))
            window.contentView = nil
        }
    }

    /// The longest vertical run of the frame's green, in points. Only lines count, not
    /// the filled buttons of that color.
    private static func longestGreenColumn(_ rep: NSBitmapImageRep, scale: CGFloat) -> CGFloat {
        func isGreen(_ x: Int, _ y: Int) -> Bool {
            guard x >= 0, x < rep.pixelsWide, let color = rep.colorAt(x: x, y: y) else { return false }
            return color.greenComponent > 0.85 && color.redComponent < 0.7 && color.blueComponent < 0.6
        }
        var longest = 0
        for x in 0..<rep.pixelsWide {
            var run = 0
            for y in 0..<rep.pixelsHigh {
                run = isGreen(x, y) && !(isGreen(x - 5, y) && isGreen(x + 5, y)) ? run + 1 : 0
                longest = max(longest, run)
            }
        }
        return CGFloat(longest) / scale
    }

    /// Every step over the real player and extension, saved for review when `LCMP_UI_SNAPSHOTS` is set.
    /// The place the sentence speaks of must exist on screen, so the green frame must be drawn.
    @Test func theFrameIsDrawnAtEveryStep() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("lcmp-guide-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        var document = LibraryDocument()
        document.tracks = ["Night/One", "Night/Two", "Walk/Three", "Walk/Four"].map { LibraryTrack(name: $0, reference: TrackReference(bookmark: nil, lastKnownURL: root.appendingPathComponent("\($0).wav")), registration: .folder) }
        let empty = LibraryDocument()
        let cases: [(String, FirstRunGuide.Step, ExtensionSection, Bool, LibraryDocument)] = [
            ("0-welcome", .welcome, .playlist, false, empty), ("1-closed", .source, .playlist, false, empty), ("1-tab", .source, .playlist, true, empty), ("1-register", .source, .source, true, empty),
            ("2-after-registering", .playlist, .source, true, document), ("2-add", .playlist, .playlist, true, document),
            ("4-seek", .seek, .playlist, true, document), ("5-tab", .design, .playlist, true, document), ("5-designs", .design, .visualization, true, document),
            ("6-finished", .finished, .visualization, true, document)]
        for (index, (name, step, section, visible, document)) in cases.enumerated() {
            let store = JSONLibraryStore(url: root.appendingPathComponent("library-\(index).json"))
            try JSONEncoder().encode(document).write(to: store.url)
            let playback = PlaybackController(); defer { playback.close() }
            let library = LibraryController(playback: playback, store: store)
            let preferences = MemoryPreferences(); preferences.set("\(step.rawValue)", forKey: FirstRunGuide.preferenceKey)
            let presentation = PlayerPresentation(preferences: preferences)
            presentation.guide.start(library: library)
            #expect(presentation.guide.step == step, "\(name) \(library.error ?? "")")
            if visible { presentation.toggleExtension() }
            presentation.section = section
            let view = VStack(spacing: 4) {
                PlayerView(playback: playback, presentation: presentation, library: library, chooseFile: {}, toggleExtension: {})
                if visible {
                    ExtensionView(playback: playback, presentation: presentation, library: library,
                                  actions: LibraryActions(files: { _ in }, folder: {}, repair: { _ in }, importPlaylist: {}, exportPlaylist: { _ in })).frame(width: 360, height: 300)
                }
            }
            let host = NSHostingView(rootView: view); host.frame = CGRect(x: 0, y: 0, width: 360, height: visible ? 514 : 210)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            for _ in 0..<8 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(20)) }
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds)); host.cacheDisplay(in: host.bounds, to: rep)
            let framed = Self.longestGreenColumn(rep, scale: CGFloat(rep.pixelsHigh) / host.bounds.height) >= 20
            // The first and the last panel frame nothing, but show other green edges.
            if step.number != nil { #expect(framed, "\(name)") }
            if let directory = ProcessInfo.processInfo.environment["LCMP_UI_SNAPSHOTS"] {
                try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
                try #require(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: directory).appendingPathComponent("guide-\(name).png"))
            }
            window.contentView = nil
        }
    }
}
#endif
