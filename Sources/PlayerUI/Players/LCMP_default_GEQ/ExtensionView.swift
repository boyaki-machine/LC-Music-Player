import SwiftUI
import PlaybackCore
import LibraryCore
import AudioProcessingCore
import Localization

@MainActor public struct LibraryActions {
    public var files: (UUID?) -> Void
    public var folder: () -> Void
    public var repair: (UUID) -> Void
    public var importPlaylist: () -> Void
    public var exportPlaylist: (UUID) -> Void
    /// Picks songs of the Music library (iPhone only); the optional playlist receives them too.
    public var musicLibrary: ((UUID?) -> Void)?
    public init(files: @escaping (UUID?) -> Void, folder: @escaping () -> Void, repair: @escaping (UUID) -> Void,
                importPlaylist: @escaping () -> Void, exportPlaylist: @escaping (UUID) -> Void,
                musicLibrary: ((UUID?) -> Void)? = nil) {
        self.files = files; self.folder = folder; self.repair = repair
        self.importPlaylist = importPlaylist; self.exportPlaylist = exportPlaylist
        self.musicLibrary = musicLibrary
    }
}

public struct ExtensionView: View {
    let playback: PlaybackController
    let library: LibraryController
    @Bindable var presentation: PlayerPresentation
    let actions: LibraryActions
    let showAcknowledgements: () -> Void
    let resizeExtension: (CGFloat) -> Void
    @State private var screen: Screen = .list
    @State private var browsingID: UUID?
    @State private var sourceID: UUID?
    @State private var originID: UUID?
    @State private var name = ""
    @State private var checked: Set<UUID> = []
    @State private var confirmPlaylist: UUID?
    @State private var confirmSource: UUID?
    @State private var confirmFolder: SourceFolderGroup?
    @State private var searchingSources = false
    @State private var sourceQuery = ""
    @State private var selectingSources = false
    @State private var selectedSources: Set<UUID> = []
    @State private var confirmSelection = false
    /// The selection came from choosing duplicates: removing it moves playlist entries to the copies that stay.
    @State private var duplicateSelection = false
    @State private var choosingDuplicates = false
    @State private var sourceCatalog = SourceCatalogCache()
    @FocusState private var searchFocused: Bool
    @State private var rowDrag: RowDrag?
    @State private var reveal = UUID()
    @State private var addGroupOpen = false
    private enum Screen { case list, chooser, manage, create, rename, add }
    #if os(iOS)
    private static let indexWidth: CGFloat = 22
    #else
    private static let indexWidth: CGFloat = 16
    #endif
    private struct RowDrag { let entryID: UUID; let index: Int; var offset: CGFloat }
    public init(playback: PlaybackController, presentation: PlayerPresentation, library: LibraryController, actions: LibraryActions,
                resizeExtension: @escaping (CGFloat) -> Void = { _ in }, showAcknowledgements: @escaping () -> Void = {}) {
        self.playback = playback; self.presentation = presentation; self.library = library; self.actions = actions
        self.resizeExtension = resizeExtension
        self.showAcknowledgements = showAcknowledgements
    }
    /// One card per visualization design: thumbnail, title and tagline. The chosen card is outlined in green.
    private func designCard(_ design: VisualizationDesign) -> some View {
        let selected = presentation.visualizationDesign == design
        let accent = Color(red: 0.45, green: 0.95, blue: 0.36)
        return Button { presentation.setVisualizationDesign(design); presentation.guide.designChosen() } label: {
            HStack(spacing: 10) {
                VisualizationThumbnail(design: design).frame(width: 64, height: 48).clipShape(RoundedRectangle(cornerRadius: 3))
                VStack(alignment: .leading, spacing: 3) {
                    Text(design.title).font(.ui(14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.8)
                        .foregroundStyle(selected ? accent : Color.white.opacity(0.92))
                    // The tagline may wrap to a second line.
                    Text(design.tagline).font(.ui(11)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(selected ? accent.opacity(0.9) : Color.white.opacity(0.72))
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(red: 0.16, green: 0.28, blue: 0.38)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? accent : Color.white.opacity(0.1), lineWidth: selected ? 2.5 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(design.title).accessibilityValue(design.tagline)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private var viewed: MusicPlaylist? { library.playlist(browsingID) ?? library.currentPlaylist ?? library.document.playlists.first }
    private var indicator: Color {
        playback.state == .playing ? Color(red: 0.62, green: 0.91, blue: 0.74) : playback.state == .paused ? Color(red: 0.88, green: 0.76, blue: 0.55) : Color(white: 0.7)
    }
    private var currentWord: String { playback.state == .playing ? localized("再生中", "Playing") : playback.state == .paused ? localized("一時停止", "Paused") : localized("選択中", "Selected") }
    public var body: some View {
        GeometryReader { geometry in
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                ForEach(ExtensionSection.allCases, id: \.self) { section in
                    Button {
                        presentation.section = section
                        if section == .playlist { openCurrent() }
                        else if section == .source { sourceID = nil; originID = nil }
                    } label: {
                        // Icon beside the title; a long translated title shrinks before it truncates.
                        HStack(spacing: 4) {
                            ExtensionTabIcon(section: section, size: 11)
                            Text(section.title).font(.ui(12)).lineLimit(1).minimumScaleFactor(0.7)
                        }.frame(maxWidth: .infinity).padding(.vertical, 6)
                            .overlay(alignment: .bottom) { if presentation.section == section { Rectangle().fill(Color(red: 0.66, green: 0.85, blue: 0.74)).frame(height: 1) } }
                    }.buttonStyle(.plain).foregroundStyle(presentation.section == section ? Color.white.opacity(0.9) : Color.white.opacity(0.6))
                        .accessibilityLabel(section.title).accessibilityAddTraits(presentation.section == section ? .isSelected : [])
                        .guideTarget(section.guideTarget)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                switch presentation.section {
                case .playlist: playlistContent
                case .source: sourceContent
                case .visualization:
                    if let display = presentation.alwaysOnDisplay {
                        HStack { Spacer(); AlwaysOnToggle(display: display) }
                    }
                    // Four cards no longer fit; scroll like the other tabs, with the same fine scroller.
                    scrolled {
                        VStack(spacing: 8) {
                            ForEach(VisualizationDesign.allCases, id: \.self) { designCard($0) }
                        }.padding(.vertical, 2).padding(.horizontal, 1).guideTarget(.designs)
                    }.accessibilityIdentifier("visualizationDesign")
                case .settings:
                    scrolled {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(localized("再生と表示", "Playback and display"))
                            SettingRow(localized("言語", "Language")) {
                                // Each language is named in itself, so that it can be found from any other.
                                Picker(localized("言語", "Language"), selection: Binding(get: { LanguageSettings.shared.choice },
                                    set: { LanguageSettings.shared.choose($0); library.languageChanged() })) {
                                    Text(localized("自動", "Automatic")).tag(LanguageChoice.automatic)
                                    Text(verbatim: "日本語").tag(LanguageChoice.japanese)
                                    Text(verbatim: "English").tag(LanguageChoice.english)
                                }.labelsHidden().fixedSize().accessibilityIdentifier("appLanguage")
                            }
                            SettingRow(localized("曲ごとの音量をそろえる", "Level the volume of songs")) {
                                Toggle(localized("曲ごとの音量をそろえる", "Level the volume of songs"), isOn: Binding(get: { library.normalizesVolume },
                                    set: { library.setNormalizesVolume($0) })).switchAtTheEdge()
                            } details: {
                                Text(localized("曲全体の音量とピークを測定して音量補正します。", "Measures each song's loudness and peak, and adjusts its volume."))
                                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                if library.normalizesVolume {
                                    // Every control sits at the right edge, where the listener looks for it.
                                    HStack(spacing: 8) {
                                        Text(localized("目標音量", "Target loudness")).foregroundStyle(.secondary)
                                        Spacer(minLength: 0)
                                        Picker(localized("目標音量", "Target loudness"), selection: Binding(get: { library.normalizationSettings.targetLUFS },
                                            set: { library.setNormalizationTarget($0) })) {
                                            Text(localized("基準 −23 LUFS", "Standard −23 LUFS")).tag(-23.0)
                                            Text("−18 LUFS").tag(-18.0)
                                            Text("−16 LUFS").tag(-16.0)
                                        }.labelsHidden().fixedSize()
                                    }
                                    switch library.levelMeasurement {
                                    case .disabled: EmptyView()
                                    case .pending: Text(localized("音量補正：未測定／準備待ち", "Volume adjustment: not measured yet")).foregroundStyle(.secondary)
                                    case .failed: Text(localized("音量を測定できません。対象曲を選び直して再試行してください。", "The loudness could not be measured. Select the song again to retry.")).foregroundStyle(.orange)
                                    case .complete(let result):
                                        Text(result.levels.loudness.value.map { String(format: localized("全曲音量：%.1f LUFS", "Song loudness: %.1f LUFS"), $0) } ?? localized("全曲音量：無音／測定対象外", "Song loudness: silent or not measurable"))
                                        Text(result.levels.truePeak == 0 ? localized("ピーク：無音", "Peak: silent") : String(format: localized("ピーク：%.1f dBTP", "Peak: %.1f dBTP"), result.levels.truePeakDBTP))
                                    }
                                    if let plan = playback.normalizationPlan {
                                        Text(String(format: localized("補正：%+.1f dB", "Adjustment: %+.1f dB"), plan.gainDB))
                                        if plan.constraint == .peakLimited || plan.constraint == .boostLimited {
                                            Text(localized("ピークまたは増幅上限により、目標より小さく再生します。", "Plays below the target because of the peak or the boost limit."))
                                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                }
                            }
                            SettingRow(localized("重低音を強調", "Bass boost")) {
                                // Segments show every choice at once; a menu of single characters hid where to tap.
                                Picker(localized("重低音を強調", "Bass boost"), selection: Binding(get: { library.bassEnhancement },
                                    set: { library.setBassEnhancement($0) })) {
                                    Text(localized("切", "Off")).tag(BassEnhancement.off)
                                    Text(localized("弱", "Low")).tag(BassEnhancement.light)
                                    Text(localized("強", "High")).tag(BassEnhancement.strong)
                                }.pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityIdentifier("bassEnhancement")
                            } details: {
                                Text(localized("キックやタムなどの低音の立ち上がりを強めます。", "Strengthens the attack of low sounds such as kicks and toms."))
                                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            SettingRow(localized("最大音量を測定", "Measure peak level")) {
                                Toggle(localized("最大音量を測定", "Measure peak level"), isOn: Binding(get: { library.measuresMaximumVolume },
                                    set: { library.setMeasuresMaximumVolume($0) })).switchAtTheEdge()
                            } details: {
                                Text(localized("最大サンプル音量を表示します。", "Shows the highest sample level."))
                                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                switch library.peakMeasurement {
                                case .disabled: EmptyView()
                                case .pending: Text(localized("最大音量：未測定／測定待ち", "Peak level: not measured yet")).foregroundStyle(.secondary)
                                case .complete(let peak):
                                    Text(peak.samplePeak == 0 ? localized("最大音量：無音", "Peak level: silent") : String(format: localized("最大音量：%.1f dBFS", "Peak level: %.1f dBFS"), peak.peakDBFS))
                                case .failed: Text(localized("最大音量を測定できませんでした。", "The peak level could not be measured.")).foregroundStyle(.secondary)
                                }
                            }
                            #if os(macOS)
                            Text(localized("⌘O 音源登録 · Space 再生／一時停止\n⌘M 最小化 · ⌘W 閉じる · ⌘Q 終了", "⌘O Add music · Space Play/Pause\n⌘M Minimize · ⌘W Close · ⌘Q Quit"))
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            #endif
                            Divider()
                            linkRow(localized("案内を最初から見る", "Restart the guide")) { presentation.guide.restart(hasSongs: !library.document.tracks.isEmpty) }
                            Divider()
                            Text(localized("このアプリについて", "About this app"))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(AppVersion.displayName)
                                Text(localized("バージョン \(AppVersion.text())", "Version \(AppVersion.text())")).foregroundStyle(.secondary)
                            }.textSelection(.enabled).accessibilityElement(children: .combine).accessibilityIdentifier("appVersion")
                            AcknowledgementsButton(action: showAcknowledgements)
                                .frame(height: 24)

                        }
                        #if os(macOS)
                        // The switches stay clear of the scroller, which takes clicks across its width.
                        .padding(.trailing, SourceFolderList.scrollerClearance)
                        #endif
                    }

                }
            }.font(.ui(12)).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            if library.showsPreparationNotice { Text(library.preparationStage ?? localized("再生を準備しています…", "Preparing playback…")).font(.ui(11)) }
            if library.isBusy { HStack(spacing: 6) { ProgressView().controlSize(.mini); Text(localized("音源を登録しています…", "Adding music…")).font(.ui(11)) } }
            if let notice = library.error ?? library.message ?? playback.error?.localizedDescription {
                HStack(alignment: .top, spacing: 4) {
                    Text(notice).font(.ui(11)).foregroundStyle(library.error == nil ? Color.white.opacity(0.6) : .orange).lineLimit(2).textSelection(.enabled)
                    Spacer(minLength: 0)
                    if library.editsEnabled, library.error != nil || library.message != nil {
                        Button { library.clearNotice() } label: { Image(systemName: "xmark").font(.ui(10)) }.buttonStyle(.plain).accessibilityLabel(localized("通知を閉じる", "Dismiss the notice"))
                    }
                }
            }
        }.padding(.horizontal, 12).padding(.vertical, 10)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(PlayerGlassBackground()).foregroundStyle(.white.opacity(0.85))
            .guideOverlay(.extensionPanel, playback: playback, library: library, presentation: presentation)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.12), lineWidth: 1).allowsHitTesting(false))
            .overlay(alignment: .bottom) { ExtensionResizeHandle(resize: resizeExtension).frame(height: 10).padding(.horizontal, 12) }
            .preferredColorScheme(.dark)
            .onChange(of: presentation.extensionVisible) { _, visible in if visible { openCurrent() } }
            .onChange(of: guideScreen, initial: true) { _, screen in presentation.guide.screen = screen }
            .confirmationDialog(localized("プレイリストを削除しますか？音源は残ります。", "Delete the playlist? Its songs stay in the library."), isPresented: Binding(get: { confirmPlaylist != nil }, set: { if !$0 { confirmPlaylist = nil } })) {
                Button(localized("プレイリストを削除", "Delete Playlist"), role: .destructive) { if let id = confirmPlaylist { library.deletePlaylist(id) }; confirmPlaylist = nil }
            }
            .confirmationDialog(sourceQuestion, isPresented: Binding(get: { confirmSource != nil }, set: { if !$0 { confirmSource = nil } })) {
                Button(localized("ライブラリから除外", "Remove from Library"), role: .destructive) { searchFocused = false; if let id = confirmSource { library.excludeTrack(id) }; confirmSource = nil; sourceID = nil }
            }
            .confirmationDialog(folderQuestion,
                                isPresented: Binding(get: { confirmFolder != nil }, set: { if !$0 { confirmFolder = nil } })) {
                Button(confirmFolder?.isAlbum == true ? localized("アルバムを除外", "Remove Album") : localized("フォルダを除外", "Remove Folder"), role: .destructive) { searchFocused = false; if let group = confirmFolder { library.excludeTracks(group.tracks.map(\.id)) }; confirmFolder = nil }
            }
            .confirmationDialog(duplicateSelection
                                ? localized("選んだ\(selectedSources.count)曲を、ライブラリから除外します。プレイリストに入っている曲は、残す方の曲に付け替えます。元ファイルは削除しません。", "Removes the \(songCount(selectedSources.count)) you selected from the library. Playlists that contain them will use the kept copies. The original files are not deleted.")
                                : localized("選んだ\(selectedSources.count)曲を、ライブラリと各プレイリストから除外します。元ファイルは削除しません。", "Removes the \(songCount(selectedSources.count)) you selected from the library and all playlists. The original files are not deleted."), isPresented: $confirmSelection) {
                Button(localized("\(selectedSources.count)曲を除外", "Remove \(songCount(selectedSources.count))"), role: .destructive) {
                    // Command-Z then takes back the removal, not the words of the search.
                    searchFocused = false
                    let ids = library.document.tracks.map(\.id).filter(selectedSources.contains)
                    if duplicateSelection { library.excludeDuplicates(ids) } else { library.excludeTracks(ids) }
                    selectedSources = []; selectingSources = false; duplicateSelection = false
                }
            }
        }
    }
    private var guideScreen: GuideScreen {
        GuideScreen(page: screen == .list ? .list : screen == .add ? .add : .other, listName: viewed?.name,
                    hasChoice: !checked.isEmpty, hasOpenGroup: addGroupOpen)
    }
    /// The guide's panel lies over the bottom of the lists in its last steps: what it hides can be scrolled out.
    private var guideInset: CGFloat {
        guard let step = presentation.guide.step else { return 0 }
        return GuideOverlay.place(of: step, extensionVisible: true) == .extensionBottom ? 110 : 0
    }
    private func linkRow(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack { Text(title); Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary) }.padding(.vertical, 3).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private var sourceQuestion: String {
        let name = confirmSource.flatMap(library.track)?.name ?? ""
        return localized("「\(name)」を、ライブラリと各プレイリストから除外します。元ファイルは削除しません。",
                         "Removes “\(name)” from the library and all playlists. The original file is not deleted.")
    }
    private var folderQuestion: String {
        let name = confirmFolder?.name ?? "", count = confirmFolder?.tracks.count ?? 0
        return localized("「\(name)」の\(count)曲を、ライブラリと各プレイリストから除外します。元ファイルは削除しません。",
                         "Removes \(songCount(count)) in “\(name)” from the library and all playlists. The original files are not deleted.")
    }
    /// Chooses every copy but one of each song; the kind of file to keep comes first.
    private func chooseDuplicates(_ sets: [[UUID]], keep: DuplicateTracks.Keep) {
        choosingDuplicates = true
        Task { @MainActor in
            defer { choosingDuplicates = false }
            let lossless = await library.losslessFlags(Array(sets.joined()))
            selectedSources = Set(DuplicateTracks.surplus(sets, keep: keep, lossless: lossless, memberships: library.document.playlistMemberships))
            duplicateSelection = true
        }
    }
    private func closeSourceSearch() { searchingSources = false; sourceQuery = ""; searchFocused = false }
    private func openCurrent() {
        browsingID = library.document.currentPlaylistID ?? library.document.playlists.first?.id
        screen = .list; sourceID = nil; reveal = UUID()
    }
    private func scrolled<Content: View>(revealID: UUID? = nil, rowIndex: Int? = nil, @ViewBuilder content: () -> Content) -> some View {
        ScrollView { content().frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, guideInset).background(RefinedScrollStyle(revealID: revealID, rowIndex: rowIndex)) }
            .guideTarget(.scrollArea)
    }
    private func header(_ title: String, back: @escaping () -> Void) -> some View {
        HStack(spacing: 14) { Button(action: back) { Label(localized("戻る", "Back"), systemImage: "chevron.left") }.buttonStyle(.plain); Text(title).fontWeight(.medium).lineLimit(1); Spacer(minLength: 0) }
    }
    @ViewBuilder private var playlistContent: some View {
        switch screen {
        case .list:
            HStack(spacing: 0) {
                Text(viewed?.id == library.document.currentPlaylistID ? localized("現在の再生リスト", "Current playlist") : localized("プレイリスト", "Playlist")).fontWeight(.medium); Spacer()
                // Playback mode toggles (a future repeat joins here), spaced apart against mistaken taps by a finger.
                HStack(spacing: 28) {
                    ShuffleToggle(isOn: library.shufflesPlayback) { library.setShufflesPlayback(!library.shufflesPlayback) }
                    SleepTimerToggle(timer: library.sleepTimer, count: library.sleepTimerCount,
                                     toggle: { library.setSleepTimer(library.sleepTimer == nil) }, choose: library.setSleepTimerCount)
                }
                // Leaves as much room before the count as between the lit pictograms (about 42pt).
                .padding(.trailing, 37)
                Text(songCount(viewed?.entries.count ?? 0)).foregroundStyle(.secondary)
            }
            HStack {
                Button { screen = .chooser } label: { HStack { Text(viewed?.name ?? localized("リストを選択", "Choose a playlist")).lineLimit(1); Spacer(); Image(systemName: "chevron.right") } }.buttonStyle(.plain)
                Button(localized("管理", "Manage")) { screen = .manage }.buttonStyle(.plain)
            }.padding(.vertical, 5)
                scrolled(revealID: reveal, rowIndex: viewed?.id == library.document.currentPlaylistID ? library.currentIndex : nil) {
                    LazyVStack(spacing: 2) {
                        if let list = viewed {
                            ForEach(Array(list.entries.enumerated()), id: \.element.id) { i, entry in
                                if let track = library.track(entry.trackID) { playlistRow(track, entry: entry, index: i, list: list).id(entry.id) }
                            }
                            if list.entries.isEmpty { Text(localized("曲がありません。「曲を追加」から登録できます。", "No songs yet. Use “Add Songs” to add some.")).foregroundStyle(.secondary).padding(.vertical, 16) }
                        } else { Text(localized("管理からプレイリストを作成してください。", "Create a playlist from Manage.")).foregroundStyle(.secondary).padding(.vertical, 16) }
                    }
                }
            HStack(spacing: 8) {
                Button { checked = []; screen = .add } label: { Label(localized("曲を追加", "Add Songs"), systemImage: "plus") }.disabled(viewed == nil || !library.canEdit)
                    .guideTarget(.addSongs)
                if let list = viewed, !list.entries.isEmpty, list.id != library.document.currentPlaylistID || library.currentEntry == nil {
                    Button { library.playPlaylist(list.id) } label: { Label(localized("このリストを再生", "Play This List"), systemImage: "play.fill") }.disabled(!library.canEdit)
                        .guideTarget(.playThisList)
                }
            }.buttonStyle(SoftGlassButtonStyle())
        case .chooser:
            header(localized("プレイリストを選択", "Choose a Playlist")) { screen = .list }
            scrolled {
                VStack(spacing: 0) {
                    ForEach(library.document.playlists) { list in
                        Button { browsingID = list.id; screen = .list } label: { HStack { Text(list.name).lineLimit(1); Spacer(); Text(songCount(list.entries.count)).foregroundStyle(.secondary) }.padding(.vertical, 10) }.buttonStyle(.plain)
                        Divider().overlay(.white.opacity(0.08))
                    }
                }
            }
        case .manage:
            header(localized("プレイリストを管理", "Manage Playlists")) { screen = .list }
            scrolled {
                VStack(spacing: 6) {
                    ForEach(library.document.playlists) { list in
                        HStack {
                            Button { browsingID = list.id; screen = .list } label: { Text(list.name).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading) }.buttonStyle(.plain)
                            smallButton("pencil", localized("\(list.name)の名前を変更", "Rename \(list.name)")) { browsingID = list.id; name = list.name; screen = .rename }
                            smallButton("trash", localized("\(list.name)を削除", "Delete \(list.name)")) { confirmPlaylist = list.id }
                        }.padding(.vertical, 5).disabled(!library.canEdit)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                Button { name = ""; screen = .create } label: { Label(localized("プレイリストを作成", "New Playlist"), systemImage: "text.badge.plus") }.disabled(!library.canEdit)
                HStack(spacing: 8) {
                    Button(localized("M3U8を読み込む…", "Import M3U8…"), action: actions.importPlaylist).disabled(!library.canEdit)
                    Button(localized("書き出す…", "Export…")) { if let id = viewed?.id { actions.exportPlaylist(id) } }.disabled(viewed == nil || !library.canEdit)
                }
            }.buttonStyle(SoftGlassButtonStyle())
        case .create, .rename:
            header(screen == .create ? localized("新しいプレイリスト", "New Playlist") : localized("名前を変更", "Rename")) { screen = .manage }
            VStack(alignment: .leading, spacing: 12) {
                Text(localized("プレイリスト名", "Playlist name")).foregroundStyle(.secondary)
                TextField(localized("例：週末のドライブ", "Example: Weekend Drive"), text: $name).textFieldStyle(.roundedBorder).onSubmit(saveName)
                HStack {
                    Button(localized("キャンセル", "Cancel")) { screen = .manage }
                    Button(screen == .create ? localized("作成", "Create") : localized("変更", "Rename"), action: saveName).disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !library.canEdit)
                }.buttonStyle(SoftGlassButtonStyle())
            }.padding(.top, 12)
            Spacer(minLength: 0)
        case .add:
            header(localized("「\(viewed?.name ?? "")」へ曲を追加", "Add Songs to “\(viewed?.name ?? "")”")) { screen = .list }
            let addedIDs = Set(viewed?.entries.map(\.trackID) ?? [])
            HStack(spacing: 0) {
                Text(localized("ライブラリから選択", "Choose from the library")).foregroundStyle(.secondary); Spacer()
                HideAddedToggle(isOn: presentation.hidesAddedTracks) {
                    presentation.setHidesAddedTracks(!presentation.hidesAddedTracks)
                    if presentation.hidesAddedTracks { checked.subtract(addedIDs) }
                }
            }
            scrolled {
                SourceFolderSections(tracks: library.document.tracks, hidden: presentation.hidesAddedTracks ? addedIDs : [],
                                     opensFirst: presentation.guide.opensFirstGroup, openChanged: { addGroupOpen = $0 }) { track in
                    let added = addedIDs.contains(track.id)
                    PlaylistTrackChoice(name: track.name, added: added,
                        selected: Binding(get: { checked.contains(track.id) }, set: { if $0 { checked.insert(track.id) } else { checked.remove(track.id) } }))
                        .frame(minHeight: 32)
                        .disabled(library.unavailable[track.id] != nil || !library.canEdit)
                }.padding(.vertical, 3).guideTarget(.choices)
            }
            HStack(spacing: 8) {
                Button { actions.files(viewed?.id) } label: { Label(localized("ファイルから…", "Files…"), systemImage: "folder") }.disabled(!library.canEdit)
                if let musicLibrary = actions.musicLibrary {
                    Button { musicLibrary(viewed?.id) } label: { Label(localized("ミュージックから…", "Music…"), systemImage: "music.note") }.disabled(!library.canEdit)
                }
                Button(localized("選んだ\(checked.count)曲を追加", "Add \(songCount(checked.count))")) {
                    if let id = viewed?.id { library.addTracks(library.document.tracks.filter { checked.contains($0.id) }.map(\.id), to: id); if library.error == nil { screen = .list } }
                }.disabled(checked.isEmpty || !library.canEdit).guideTarget(.addChosen)
            }.buttonStyle(SoftGlassButtonStyle())
        }
    }
    private func saveName() {
        if screen == .create {
            if let id = library.createPlaylist(name) { browsingID = id; screen = .list }
        } else if let id = viewed?.id { library.renamePlaylist(id, name: name); if library.error == nil { screen = .list } }
    }
    private func smallButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.ui(11)).frame(width: 24, height: 32).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityLabel(label).help(label)
    }
    private func playlistRow(_ track: LibraryTrack, entry: PlaylistEntry, index: Int, list: MusicPlaylist) -> some View {
        let current = entry.id == library.document.currentEntryID
        let missing = library.unavailable[track.id] != nil
        let dragged = rowDrag?.entryID == entry.id
        let target = rowDrag.map { PlaylistReorder.target(from: $0.index, offset: $0.offset, count: list.entries.count) }
        let insertion: Alignment? = rowDrag.flatMap { drag in
            guard !dragged, target == index else { return nil }
            return drag.index < index ? .bottom : .top
        }
        return HStack(spacing: 6) {
            Text(current ? (playback.state == .playing ? "▸" : playback.state == .paused ? "Ⅱ" : "•") : String(format: "%02d", index + 1)).font(.ui(11)).foregroundStyle(.secondary).frame(width: Self.indexWidth)
            Button {
                activatePlaylistRow(track, entry: entry, list: list, clickCount: 1)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    OverflowTitle(name: track.name).foregroundStyle(current ? indicator : .white.opacity(0.85))
                        .shadow(color: current && playback.state == .playing ? indicator.opacity(0.45) : .clear, radius: 4)
                    HStack(spacing: 5) {
                        Text(missing ? localized("ファイルが見つからないか、アクセスできません", "The file is missing or cannot be accessed") : track.reference.lastKnownURL.pathExtension.uppercased())
                            .foregroundStyle(missing ? Color.orange.opacity(0.85) : .white.opacity(0.55)).lineLimit(1)
                        if current { Text(currentWord).foregroundStyle(indicator).fixedSize() }
                    }.font(.ui(11))
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.buttonStyle(.plain).accessibilityLabel(track.name + (current ? localized("、", ", ") + currentWord : "") + (missing ? localized("、音源を確認", ", check the source") : ""))
                .overlay(PlaylistClickSurface(entryID: entry.id, drag: library.canEdit && list.entries.count > 1 ? { phase in
                    dragRow(phase, entry: entry, index: index, list: list)
                } : nil) { count in
                    activatePlaylistRow(track, entry: entry, list: list, clickCount: count)
                }.accessibilityHidden(true))
            PlaylistRowActions(name: track.name, canMoveUp: index > 0 && library.canEdit,
                               canMoveDown: index + 1 < list.entries.count && library.canEdit, canRemove: library.canEdit,
                               moveUp: { library.moveEntry(entry.id, in: list.id, offset: -1) },
                               moveDown: { library.moveEntry(entry.id, in: list.id, offset: 1) },
                               remove: { library.removeEntry(entry.id, from: list.id) })
                .frame(width: 72, height: 32)
        }.frame(height: 44).padding(.horizontal, 3)
            .overlay(alignment: .leading) { if current { RoundedRectangle(cornerRadius: 1).fill(indicator.opacity(playback.state == .playing ? 0.55 : 0.3)).frame(width: 2, height: 22) } }
            .overlay(alignment: .bottom) { Rectangle().fill(.white.opacity(0.05)).frame(height: 1) }
            // The lifted row is opaque so the row it passes over does not show through.
            .background { if dragged { RoundedRectangle(cornerRadius: 6).fill(Color(white: 0.27)).shadow(color: .black.opacity(0.4), radius: 6, y: 2) } }
            .overlay(alignment: insertion ?? .top) {
                // The insertion line sits in the 2pt gap between rows.
                if insertion != nil {
                    RoundedRectangle(cornerRadius: 1).fill(Color(red: 0.66, green: 0.85, blue: 0.74)).frame(height: 2)
                        .offset(y: insertion == .bottom ? 2 : -2).allowsHitTesting(false)
                }
            }
            .offset(y: dragged ? rowDrag?.offset ?? 0 : 0).zIndex(dragged ? 1 : 0)
    }
    private func dragRow(_ phase: PlaylistRowDrag, entry: PlaylistEntry, index: Int, list: MusicPlaylist) {
        switch phase {
        case .moved(let offset): rowDrag = RowDrag(entryID: entry.id, index: index, offset: offset)
        case .cancelled: rowDrag = nil
        case .ended(let offset):
            rowDrag = nil
            let target = PlaylistReorder.target(from: index, offset: offset, count: list.entries.count)
            if target != index { library.moveEntry(entry.id, in: list.id, to: PlaylistReorder.destination(from: index, target: target)) }
        }
    }
    private func activatePlaylistRow(_ track: LibraryTrack, entry: PlaylistEntry, list: MusicPlaylist, clickCount: Int) {
        if library.unavailable[track.id] != nil {
            originID = list.id; sourceID = track.id; presentation.section = .source
        } else { library.clickEntry(entry.id, in: list.id, clickCount: clickCount) }
    }
    @ViewBuilder private var sourceContent: some View {
        if let sourceID, let track = library.track(sourceID) {
            header(localized("音源の確認", "Check the Source")) { self.sourceID = nil }
            scrolled {
                VStack(alignment: .leading, spacing: 10) {
                    Text(track.name).fontWeight(.medium).textSelection(.enabled)
                    Text(library.unavailable[sourceID] ?? localized("ファイルを参照できます", "The file is available")).foregroundStyle(library.unavailable[sourceID] == nil ? Color.white.opacity(0.6) : .orange)
                    Text(track.reference.mediaItemID == nil ? track.reference.lastKnownURL.lastPathComponent : localized("「ミュージック」のライブラリの曲", "A song in the Music library"))
                        .font(.ui(11)).foregroundStyle(.secondary).textSelection(.enabled)
                    VStack(alignment: .leading, spacing: 6) {
                        Button { actions.repair(sourceID) } label: { Label(localized("ファイルを再選択…", "Choose the File Again…"), systemImage: "folder") }
                        Button { confirmSource = sourceID } label: { Label(localized("ライブラリから除外", "Remove from Library"), systemImage: "trash") }
                    }.buttonStyle(SoftGlassButtonStyle()).disabled(!library.canEdit)
                    Text(localized("除外すると各リストの参照も外れます。元ファイルは削除しません。", "Removing it also takes it out of all playlists. The original file is not deleted.")).font(.ui(11)).foregroundStyle(.secondary)
                }
            }
            if originID != nil {
                Button { browsingID = originID; self.sourceID = nil; presentation.section = .playlist; screen = .list } label: { Label(localized("リストへ戻る", "Back to the Playlist"), systemImage: "chevron.left") }.buttonStyle(SoftGlassButtonStyle())
            }
        } else {
            let shown = sourceCatalog.groups(library.document.tracks, matching: sourceQuery, hiding: [])
            let filtering = !SourceCatalog.terms(sourceQuery).isEmpty
            // Laid out like the playlist's header: the buttons as far apart as its lit pictograms,
            // against mistaken taps, and the count at the right end.
            HStack(spacing: 0) {
                Text(localized("ライブラリ", "Library")).fontWeight(.medium); Spacer()
                HStack(spacing: 28) {
                    LEDToggle(symbol: "magnifyingglass", label: searchingSources ? localized("検索を閉じる", "Close search") : localized("音源を検索", "Search the library"), isOn: searchingSources) {
                        if searchingSources { closeSourceSearch() } else { searchingSources = true; searchFocused = true }
                    }
                    LEDToggle(symbol: "checkmark.circle", label: selectingSources ? localized("選択を終了", "Finish selecting") : localized("曲を選択して除外", "Select songs to remove"), isOn: selectingSources) {
                        selectingSources.toggle(); selectedSources = []; duplicateSelection = false
                    }.disabled(!library.canEdit || library.document.tracks.isEmpty)
                }
                .padding(.trailing, 37)
                Text(filtering ? "\(shown.reduce(0) { $0 + $1.tracks.count }) / " + songCount(library.document.tracks.count) : songCount(library.document.tracks.count))
                    .foregroundStyle(.secondary)
            }
            if searchingSources {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(localized("曲名・ファイル名・フォルダ・アルバムなど", "Title, file, folder, album…"), text: $sourceQuery).textFieldStyle(.plain).focused($searchFocused)
                        .autocorrectionDisabled().accessibilityIdentifier("sourceSearch")
                        #if os(macOS)
                        .onExitCommand(perform: closeSourceSearch)
                        #else
                        .textInputAutocapitalization(.never).submitLabel(.search)
                        #endif
                    if !sourceQuery.isEmpty {
                        Button { sourceQuery = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                            .buttonStyle(.plain).accessibilityLabel(localized("検索語を消す", "Clear the search"))
                    }
                }.padding(.horizontal, 8).padding(.vertical, 5).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 5))
            }
            if selectingSources {
                HStack(spacing: 8) {
                    Button(filtering ? localized("一致をすべて選択", "Select Found") : localized("すべて選択", "Select All")) { selectedSources.formUnion(shown.flatMap(\.tracks).map(\.id)); duplicateSelection = false }
                    Button(localized("選択を解除", "Deselect")) { selectedSources = []; duplicateSelection = false }.disabled(selectedSources.isEmpty)
                    Spacer(minLength: 0)
                    Button(localized("\(selectedSources.count)曲を除外", "Remove \(selectedSources.count)")) { confirmSelection = true }.disabled(selectedSources.isEmpty || !library.canEdit)
                }.buttonStyle(SoftGlassButtonStyle()).lineLimit(1)
                // While searching, only songs with a copy among the matches are chosen.
                let shownIDs = Set(shown.flatMap(\.tracks).map(\.id))
                let sets = sourceCatalog.duplicateSets(library.document.tracks).filter { !filtering || $0.contains(where: shownIDs.contains) }
                if !sets.isEmpty {
                    HStack(spacing: 8) {
                        Text(localized("重複\(sets.count)曲", "\(sets.count) \(sets.count == 1 ? "duplicate" : "duplicates")")).foregroundStyle(SourceFolderList.duplicateColor).fixedSize()
                        Spacer(minLength: 0)
                        Button(localized("可逆形式を残す", "Keep Lossless")) { chooseDuplicates(sets, keep: .lossless) }
                            .help(localized("FLAC・ALAC・WAV・AIFF を残し、ほかの形式の重複を選びます", "Keeps FLAC, ALAC, WAV and AIFF, and selects the duplicates in other formats"))
                        Button(localized("非可逆形式を残す", "Keep Lossy")) { chooseDuplicates(sets, keep: .lossy) }
                            .help(localized("AAC・MP3 を残し、ほかの形式の重複を選びます", "Keeps AAC and MP3, and selects the duplicates in other formats"))
                    }.buttonStyle(SoftGlassButtonStyle()).lineLimit(1).disabled(choosingDuplicates || !library.canEdit)
                }
            } else {
                HStack(spacing: 8) {
                    Button { actions.files(nil) } label: { Label(localized("ファイル", "Files"), systemImage: "doc.badge.plus") }
                    Button(action: actions.folder) { Label(localized("フォルダ", "Folder"), systemImage: "folder.badge.plus") }
                    if let musicLibrary = actions.musicLibrary {
                        Button { musicLibrary(nil) } label: { Label(localized("ミュージック", "Music"), systemImage: "music.note") }
                    }
                }.fixedSize(horizontal: false, vertical: true).buttonStyle(SoftGlassButtonStyle()).labelStyle(CompactLabelStyle()).disabled(!library.canEdit)
                    .guideTarget(.register)
            }
            scrolled {
                SourceFolderList(tracks: library.document.tracks, unavailable: library.unavailable, canRemove: library.canEdit,
                                 query: sourceQuery, selection: selectingSources ? $selectedSources : nil, catalog: sourceCatalog,
                                 marks: sourceCatalog.marks(library.document),
                                 select: { id in sourceID = id; originID = nil }, removeFolder: { confirmFolder = $0 },
                                 removeTrack: { confirmSource = $0.id })
            }
            // The keyboard leaves room for only a few rows: scrolling or touching the list puts it
            // away, keeping the words and the matches.
            .scrollDismissesKeyboard(.immediately)
            .simultaneousGesture(TapGesture().onEnded { searchFocused = false })
        }
    }
}

private extension Toggle {
    /// The iOS switch draws about 2pt past its frame, which the scroll view clipped at the edge;
    /// the inset lines its end up with the segments'.
    func switchAtTheEdge() -> some View {
        toggleStyle(.switch).labelsHidden().fixedSize().padding(.trailing, 3)
    }
}

/// One setting: its name with the control at the right edge, and what belongs to it indented below,
/// so that each explanation and measurement reads as part of its own setting.
private struct SettingRow<Control: View, Details: View>: View {
    let title: String
    @ViewBuilder let control: Control
    @ViewBuilder let details: Details
    init(_ title: String, @ViewBuilder control: () -> Control, @ViewBuilder details: () -> Details) {
        self.title = title; self.control = control(); self.details = details()
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(title).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                control
            }
            // A row without details keeps no gap for them.
            if Details.self != EmptyView.self {
                VStack(alignment: .leading, spacing: 4) { details }.padding(.leading, 14)
            }
        }
    }
}
private extension SettingRow where Details == EmptyView {
    init(_ title: String, @ViewBuilder control: () -> Control) {
        self.init(title, control: control, details: { EmptyView() })
    }
}
