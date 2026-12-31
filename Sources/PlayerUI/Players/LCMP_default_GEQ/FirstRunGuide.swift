import Foundation
import Observation
import LibraryCore
import Localization

/// Teaches a new listener the basic operations on the real screen. It moves on when the operation
/// has been done, and keeps its place for the next launch.
@Observable @MainActor
public final class FirstRunGuide {
    enum Step: Int, CaseIterable, Sendable {
        case welcome, source, playlist, play, seek, design, finished
        /// Place among the steps the listener performs; nil for the first and the last panel.
        var number: Int? { self == .welcome || self == .finished ? nil : rawValue }
        static let count = 5
    }
    enum Notice { case skipped, later }

    /// The step on screen; nil while the guide is not shown.
    private(set) var step: Step?
    /// Seen again with songs already registered: each step can be passed without doing it.
    private(set) var isReplay = false
    var explainsNoSongs = false
    private(set) var notice: Notice?
    /// What the extension shows, reported by its view: on the Mac it is a window of its own.
    var screen = GuideScreen()

    /// "finished", or the step to continue from, with a prefix for a replay.
    static let preferenceKey = "firstRunGuide"
    private static let finishedValue = "finished", replayPrefix = "replay-"
    @ObservationIgnored private let preferences: any PreferenceStoring
    @ObservationIgnored private let noticeDuration: Duration
    @ObservationIgnored private var noticeTask: Task<Void, Never>?

    init(preferences: any PreferenceStoring, noticeDuration: Duration = .seconds(5)) {
        self.preferences = preferences; self.noticeDuration = noticeDuration
    }

    /// Called once at launch, after the library has been read.
    public func start(library: LibraryController) {
        start(hasSongs: !library.document.tracks.isEmpty, libraryLoaded: library.editsEnabled && library.error == nil)
    }
    func start(hasSongs: Bool, libraryLoaded: Bool) {
        // An unreadable library only looks empty: its error comes first.
        guard step == nil, libraryLoaded else { return }
        guard let stored = preferences.object(forKey: Self.preferenceKey) as? String else {
            // Someone who has songs knows the app, and must not meet the guide after removing them all.
            if hasSongs { preferences.set(Self.finishedValue, forKey: Self.preferenceKey) } else { show(.welcome) }
            return
        }
        isReplay = stored.hasPrefix(Self.replayPrefix)
        let number = isReplay ? String(stored.dropFirst(Self.replayPrefix.count)) : stored
        if let step = Int(number).flatMap(Step.init(rawValue:)) { show(step) }
    }
    /// From the settings. The songs, playlists and settings stay as they are.
    func restart(hasSongs: Bool) {
        isReplay = hasSongs
        show(.welcome)
    }
    /// The button of the first and the last panel, and "Next" of a replay.
    func next() {
        guard let step else { return }
        if let following = Step(rawValue: step.rawValue + 1) { show(following) } else { finish() }
    }
    func skip() {
        let wasReplay = isReplay
        finish()
        if !wasReplay { show(.skipped) }
    }
    /// Closes the guide until the next launch, which continues from the same step.
    func continueLater() {
        step = nil; explainsNoSongs = false
        show(.later)
    }
    private func finish() {
        step = nil; isReplay = false; explainsNoSongs = false
        preferences.set(Self.finishedValue, forKey: Self.preferenceKey)
    }
    private func show(_ step: Step) {
        self.step = step; explainsNoSongs = false
        noticeTask?.cancel(); notice = nil
        preferences.set((isReplay ? Self.replayPrefix : "") + String(step.rawValue), forKey: Self.preferenceKey)
    }
    private func show(_ notice: Notice) {
        self.notice = notice
        noticeTask?.cancel()
        noticeTask = Task { @MainActor [weak self, noticeDuration] in
            do { try await Task.sleep(for: noticeDuration) } catch { return }
            self?.notice = nil
        }
    }

    /// What the operations of the steps leave behind.
    struct Facts: Equatable {
        var step: Step?
        var songs = 0, entries = 0
        var isPlaying = false, seekVisible = false
    }
    /// Moves on when the operation of the current step is done. The first time, an operation already
    /// done counts; a replay waits for it to be done again. One change can complete two steps, such
    /// as songs chosen straight into a playlist.
    func update(from old: Facts, to new: Facts) {
        while let step {
            let done = switch step {
            case .source: isReplay ? new.songs > old.songs : new.songs > 0
            case .playlist: isReplay ? new.entries > old.entries : new.entries > 0
            case .play: isReplay ? new.isPlaying && !old.isPlaying : new.isPlaying
            case .seek: new.seekVisible && !old.seekVisible
            case .welcome, .design, .finished: false
            }
            guard done else { return }
            next()
        }
    }
    /// A design card was pressed, even the one already shown.
    func designChosen() { if step == .design { next() } }

    /// The add screen opens its first group only while the guide asks to choose songs there.
    var opensFirstGroup: Bool { step == .playlist }
}

/// The part of the extension's state that decides what the guide points at.
struct GuideScreen: Equatable {
    enum Page { case list, add, other }
    var page = Page.list
    /// The playlist on screen, by its real name: it does not follow the language once made.
    var listName: String?
    var hasChoice = false, hasOpenGroup = false
}

extension ExtensionSection {
    var guideTarget: GuideTarget {
        switch self {
        case .playlist: .playlistTab
        case .source: .sourceTab
        case .visualization: .displayTab
        case .settings: .settingsTab
        }
    }
}

/// The places the guide frames.
enum GuideTarget: Hashable, Sendable {
    case menu, play, animation
    case playlistTab, sourceTab, displayTab, settingsTab
    case register, addSongs, choices, firstGroup, addChosen, playThisList, designs
    /// Not framed: the visible part of the list, which cuts the frames of what scrolls in it.
    case scrollArea

    var isInPlayer: Bool { self == .menu || self == .play || self == .animation }
    var scrolls: Bool { self == .choices || self == .firstGroup || self == .designs }
}

/// The sentence and the place it speaks of, decided together so that they always agree.
struct GuideCue: Equatable {
    var text: String
    var target: GuideTarget?

    struct Context {
        var extensionVisible = false
        var section = ExtensionSection.playlist
        var screen = GuideScreen()
        var hasCurrentEntry = false, isPlaying = false, isReplay = false
    }
    static func cue(for step: FirstRunGuide.Step, in context: Context) -> GuideCue {
        let click = GuideWords.click
        let openExtension = GuideCue(text: localized("右端のボタンで、拡張画面を開きます。", "Open the extension with the button on the far right."), target: .menu)
        switch step {
        case .welcome:
            return GuideCue(text: localized("曲は2段階で用意します。", "Set up your music in two steps."), target: nil)
        case .source:
            guard context.extensionVisible else { return openExtension }
            guard context.section == .source else {
                return GuideCue(text: localized("「音源」を開いてください。持っている曲の棚です。", "Open “Sources”. It holds all your songs."), target: .sourceTab)
            }
            return GuideCue(text: localized("聴きたい曲を選びます。元のファイルは動かしません。", "Choose your songs. The original files stay where they are."), target: .register)
        case .playlist:
            guard context.extensionVisible else { return openExtension }
            guard context.section == .playlist, context.screen.page != .other else {
                return GuideCue(text: context.isReplay ? localized("「リスト」を開いてください。", "Open “Playlist”.")
                                : localized("登録できました。次は「リスト」を開きます。", "Your songs are in. Next, open “Playlist”."), target: .playlistTab)
            }
            guard let name = context.screen.listName else {
                return GuideCue(text: localized("管理からプレイリストを作成してください。", "Create a playlist from Manage."), target: nil)
            }
            guard context.screen.page == .add else {
                return GuideCue(text: context.isReplay ? localized("リスト「\(name)」に、曲を追加します。", "Add songs to the playlist “\(name)”.")
                                : localized("最初のリスト「\(name)」に、曲を追加します。", "Add songs to your first playlist, “\(name)”."), target: .addSongs)
            }
            if context.screen.hasChoice { return GuideCue(text: localized("選び終えたら、追加します。", "When you have chosen, add them."), target: .addChosen) }
            if context.screen.hasOpenGroup { return GuideCue(text: localized("音源の中から、聴きたい曲を選びます。", "Choose the songs you want to hear."), target: .choices) }
            return GuideCue(text: localized("アルバムやフォルダの名前を押すと、中の曲が出ます。", "\(click) an album or folder to see its songs."), target: .firstGroup)
        case .play:
            if context.isPlaying { return GuideCue(text: localized("再生中です。このボタンで、一時停止と再開ができます。", "Now playing. This button pauses and resumes."), target: .play) }
            if context.hasCurrentEntry { return GuideCue(text: localized("再生ボタンを押してください。", "Press the play button."), target: .play) }
            guard context.extensionVisible else { return openExtension }
            guard context.section == .playlist, context.screen.page == .list else {
                return GuideCue(text: localized("「リスト」を開いてください。", "Open “Playlist”."), target: .playlistTab)
            }
            return GuideCue(text: localized("「このリストを再生」で、先頭の曲から始まります。", "“Play This List” starts from the first song."), target: .playThisList)
        case .seek:
            return GuideCue(text: localized("アニメーションを\(click)すると、シークバーが出ます。", "\(click) the animation to show the seek bar."), target: .animation)
        case .design:
            guard context.extensionVisible else { return openExtension }
            guard context.section == .visualization else { return GuideCue(text: localized("「表示」を開いてください。", "Open “Display”."), target: .displayTab) }
            return GuideCue(text: localized("好きなデザインを選んでください。", "Choose a design you like."), target: .designs)
        case .finished:
            return GuideCue(text: localized("この案内は、設定タブからもう一度見られます。", "You can see this guide again from Settings."), target: nil)
        }
    }
}

enum GuideWords {
    #if os(iOS)
    static var click: String { localized("タップ", "Tap") }
    #else
    static var click: String { localized("クリック", "Click") }
    #endif

    static func title(_ step: FirstRunGuide.Step) -> String {
        switch step {
        case .welcome: localized("LC Music Playerへようこそ", "Welcome to LC Music Player")
        case .source: localized("音源に登録します", "Add songs to Sources")
        case .playlist: localized("リストに入れます", "Put songs in a playlist")
        case .play: localized("再生します", "Play your playlist")
        case .seek: localized("好きな位置から聴けます", "Jump to any part of a song")
        case .design: localized("表示を着せ替えます", "Change the display")
        case .finished: localized("これで準備ができました", "You’re all set")
        }
    }
    static var noSongs: String {
        #if os(iOS)
        localized("Macから曲を同期するか、「ファイル」アプリに曲を入れてください。Apple Musicの配信曲は使えません。",
                  "Sync songs from your Mac, or put them in the Files app. Apple Music streams cannot be used.")
        #else
        localized("MP3・M4A・FLACなどのファイルを、Macに用意してください。Apple Musicの配信曲は使えません。",
                  "Put MP3, M4A or FLAC files on your Mac. Apple Music streams cannot be used.")
        #endif
    }
    static func notice(_ notice: FirstRunGuide.Notice) -> String {
        switch notice {
        case .skipped: localized("案内は、設定タブからもう一度見られます。", "You can see the guide again from Settings.")
        case .later: localized("次に開いたとき、続きから案内します。", "The guide will continue next time.")
        }
    }
}
