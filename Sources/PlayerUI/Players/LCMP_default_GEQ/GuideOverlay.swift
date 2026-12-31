import SwiftUI
import PlaybackCore
import LibraryCore
import Localization

/// Where the framed places are, collected from the views themselves so that the frames follow the
/// width, the language and the orientation.
struct GuideTargetKey: PreferenceKey {
    static let defaultValue: [GuideTarget: Anchor<CGRect>] = [:]
    static func reduce(value: inout [GuideTarget: Anchor<CGRect>], nextValue: () -> [GuideTarget: Anchor<CGRect>]) {
        value.merge(nextValue()) { first, _ in first }
    }
}

extension View {
    func guideTarget(_ target: GuideTarget) -> some View {
        transformAnchorPreference(key: GuideTargetKey.self, value: .bounds) { $0[target] = $1 }
    }
    @ViewBuilder func guideTarget(_ target: GuideTarget, when condition: Bool) -> some View {
        if condition { guideTarget(target) } else { self }
    }
    func guideOverlay(_ host: GuideOverlay.Host, playback: PlaybackController, library: LibraryController?, presentation: PlayerPresentation,
                      visibleWidth: CGFloat? = nil) -> some View {
        overlayPreferenceValue(GuideTargetKey.self) { anchors in
            GuideOverlay(host: host, playback: playback, library: library, presentation: presentation, visibleWidth: visibleWidth, anchors: anchors)
        }
    }
}

/// The guide over one of the two surfaces: the player or the extension. Only the panel takes
/// presses; the shade and the frame let every operation through.
struct GuideOverlay: View {
    enum Host { case player, extensionPanel }
    enum Place: Equatable { case animation, extensionTop, extensionBottom }
    let host: Host
    let playback: PlaybackController
    let library: LibraryController?
    let presentation: PlayerPresentation
    /// Less than the width of the player where its buttons need more than there is, as beside the extension on a narrow iPhone.
    var visibleWidth: CGFloat? = nil
    let anchors: [GuideTarget: Anchor<CGRect>]
    private static let green = Color(red: 0.45, green: 0.95, blue: 0.36)
    static let panelLimit: CGFloat = 400
    private var guide: FirstRunGuide { presentation.guide }

    /// The panel stays clear of the place it speaks of.
    static func place(of step: FirstRunGuide.Step, extensionVisible: Bool) -> Place {
        guard extensionVisible else { return .animation }
        return switch step {
        case .welcome, .source, .playlist, .play: .animation
        case .seek: .extensionTop
        case .design, .finished: .extensionBottom
        }
    }
    private var facts: FirstRunGuide.Facts {
        .init(step: guide.step, songs: library?.document.tracks.count ?? 0,
              entries: library?.document.playlists.reduce(0) { $0 + $1.entries.count } ?? 0,
              isPlaying: playback.state == .playing, seekVisible: presentation.seekVisible)
    }
    var body: some View {
        if let step = guide.step {
            let place = Self.place(of: step, extensionVisible: presentation.extensionVisible)
            let cue = GuideCue.cue(for: step, in: .init(extensionVisible: presentation.extensionVisible, section: presentation.section, screen: guide.screen,
                                                        hasCurrentEntry: library?.currentEntry != nil, isPlaying: playback.state == .playing, isReplay: guide.isReplay))
            GeometryReader { proxy in
                let frame = guide.explainsNoSongs ? nil : self.frame(of: cue.target, in: proxy)
                ZStack(alignment: .topLeading) {
                    if shades(cue, place: place) {
                        shade(proxy.size, around: frame)
                    }
                    if (place == .animation) == (host == .player) {
                        panel(step, cue: cue, place: place, in: proxy)
                    }
                }
            }
            .modifier(GuideProgress(guide: guide, facts: host == .player ? facts : nil))
        } else if host == .player, let notice = guide.notice {
            GeometryReader { proxy in
                let area = visible(anchors[.animation].map { proxy[$0] } ?? CGRect(origin: .zero, size: proxy.size))
                Text(GuideWords.notice(notice)).font(Self.font(12)).multilineTextAlignment(.center)
                    .padding(.horizontal, 12).padding(.vertical, 7).background(Color(white: 0.2), in: RoundedRectangle(cornerRadius: 8))
                    .padding(.horizontal, 8).frame(width: area.width)
                    .position(x: area.midX, y: area.midY).allowsHitTesting(false)
            }
            .onAppear { AccessibilityNotification.Announcement(GuideWords.notice(notice)).post() }
        }
    }
    /// Shades everything but the place to press. The animation stays bright while the panel sits at
    /// the bottom of the extension, as there the listener chooses what it shows.
    private func shades(_ cue: GuideCue, place: Place) -> Bool {
        guard let target = cue.target, !guide.explainsNoSongs else { return false }
        return target.isInPlayer == (host == .player) || place != .extensionBottom
    }
    private func frame(of target: GuideTarget?, in proxy: GeometryProxy) -> CGRect? {
        guard let target, target.isInPlayer == (host == .player), let anchor = anchors[target] else { return nil }
        var rect = proxy[anchor].insetBy(dx: target == .animation ? 3 : -4, dy: target == .animation ? 3 : -3)
        // What has scrolled out of the list is not framed.
        if target.scrolls, let area = anchors[.scrollArea] { rect = rect.intersection(proxy[area].insetBy(dx: -4, dy: 0)) }
        rect = rect.intersection(CGRect(origin: .zero, size: proxy.size).insetBy(dx: 2, dy: 2))
        return rect.isNull || rect.height < 8 ? nil : rect
    }
    private func visible(_ area: CGRect) -> CGRect {
        guard let visibleWidth else { return area }
        return area.intersection(CGRect(x: 0, y: area.minY, width: visibleWidth, height: area.height))
    }
    private func shade(_ size: CGSize, around frame: CGRect?) -> some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(CGRect(origin: .zero, size: size))
                if let frame { path.addRoundedRect(in: frame, cornerSize: CGSize(width: 8, height: 8)) }
            }.fill(.black.opacity(0.6), style: FillStyle(eoFill: true))
            if let frame {
                // The glow is a wider stroke: a shadow of a frame this large was drawn as a solid band.
                RoundedRectangle(cornerRadius: 8).stroke(Self.green.opacity(0.25), lineWidth: 6)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Self.green, lineWidth: 2))
                    .frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
    private func panel(_ step: FirstRunGuide.Step, cue: GuideCue, place: Place, in proxy: GeometryProxy) -> some View {
        let area = visible(place == .animation ? anchors[.animation].map { proxy[$0] } ?? CGRect(origin: .zero, size: proxy.size) : CGRect(origin: .zero, size: proxy.size))
        let top = place == .extensionTop ? (anchors[.playlistTab].map { proxy[$0].maxY } ?? 34) + 6 : area.minY + 6
        return GuidePanel(guide: guide, step: step, text: cue.text, offersNoSongs: step == .source && cue.target == .register && library?.document.tracks.isEmpty != false)
            .frame(width: min(Self.panelLimit, area.width - 12))
            .frame(width: area.width).offset(x: area.minX)
            .padding(.top, place == .extensionBottom ? 0 : top).padding(.bottom, 12)
            .frame(maxHeight: .infinity, alignment: place == .extensionBottom ? .bottom : .top)
    }
    /// The panel has to fit the animation, which is no taller on an iPhone than on the Mac.
    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        #if os(iOS)
        .system(size: size + 1, weight: weight)
        #else
        .system(size: size, weight: weight)
        #endif
    }
}

/// Watches the operations from the player, which is always there.
private struct GuideProgress: ViewModifier {
    let guide: FirstRunGuide
    let facts: FirstRunGuide.Facts?
    func body(content: Content) -> some View {
        content.onChange(of: facts, initial: true) { old, new in
            if let new { guide.update(from: old ?? new, to: new) }
        }
    }
}

struct GuidePanel: View {
    let guide: FirstRunGuide
    let step: FirstRunGuide.Step
    let text: String
    var offersNoSongs = false
    private static let green = Color(red: 0.45, green: 0.95, blue: 0.36)

    var body: some View {
        let title = guide.explainsNoSongs ? localized("手元に曲がないときは", "If you have no songs yet") : GuideWords.title(step)
        let text = guide.explainsNoSongs ? GuideWords.noSongs : self.text
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(GuideOverlay.font(13, weight: .bold)).foregroundStyle(Self.green)
            Text(text).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("guideText")
            if step == .welcome { flow }
            HStack(spacing: 14) {
                if guide.explainsNoSongs {
                    quiet(localized("戻る", "Back")) { guide.explainsNoSongs = false }
                    Spacer(minLength: 0)
                    prominent(localized("あとで続ける", "Continue Later")) { guide.continueLater() }
                } else {
                    if let number = step.number { dots(number) }
                    Spacer(minLength: 0)
                    if offersNoSongs { quiet(localized("曲がないときは", "No songs yet?")) { guide.explainsNoSongs = true } }
                    if step != .finished { quiet(guide.isReplay ? localized("終了", "End") : localized("スキップ", "Skip")) { guide.skip() } }
                    if step == .welcome { prominent(localized("はじめる", "Start")) { guide.next() } }
                    else if step == .finished { prominent(localized("閉じる", "Close")) { guide.next() } }
                    else if guide.isReplay { prominent(localized("次へ", "Next")) { guide.next() }
                        // Not the player's "Next", which is the next song.
                        .accessibilityLabel(localized("次へ進む", "Next step")) }
                }
            }.padding(.top, 2)
        }
        .font(GuideOverlay.font(12)).lineLimit(nil).foregroundStyle(.white.opacity(0.92))
        .padding(.horizontal, 11).padding(.vertical, 7).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(red: 0.06, green: 0.1, blue: 0.07), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Self.green.opacity(0.5), lineWidth: 1).allowsHitTesting(false))
        // A press beside the buttons must not reach the animation underneath.
        .contentShape(Rectangle()).onTapGesture {}
        .accessibilityElement(children: .contain).accessibilityIdentifier("guidePanel")
        .onChange(of: title + text, initial: true) { AccessibilityNotification.Announcement(title + localized("。", ". ") + text).post() }
    }
    /// Names and arrows on the first line, what each is on the second.
    private var flow: some View {
        HStack(alignment: .top, spacing: 7) {
            station(localized("音源", "Sources"), localized("持っている曲の棚", "all your songs"))
            Text(verbatim: "→").accessibilityHidden(true)
            station(localized("リスト", "Playlist"), localized("聴く曲を並べる", "songs to hear"))
            Text(verbatim: "→").accessibilityHidden(true)
            station(localized("再生", "Play"), localized("音楽を楽しむ", "enjoy it"))
        }.fixedSize()
    }
    private func station(_ name: String, _ explanation: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(name).fontWeight(.semibold).foregroundStyle(Self.green)
            Text(explanation).font(GuideOverlay.font(10)).foregroundStyle(.white.opacity(0.75))
        }.accessibilityElement(children: .combine)
    }
    private func dots(_ number: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(1...FirstRunGuide.Step.count, id: \.self) { index in
                Circle().fill(index <= number ? Self.green : .clear).stroke(Self.green, lineWidth: 1).frame(width: 7, height: 7)
            }
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel(localized("\(FirstRunGuide.Step.count)つのうち\(number)つ目", "Step \(number) of \(FirstRunGuide.Step.count)"))
    }
    private func quiet(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).foregroundStyle(.white.opacity(0.7)).padding(.vertical, 4).contentShape(Rectangle().inset(by: -7)) }.buttonStyle(.plain)
    }
    private func prominent(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).fontWeight(.semibold).foregroundStyle(Color(red: 0.04, green: 0.1, blue: 0.03)).padding(.horizontal, 11).padding(.vertical, 4)
                .background(Self.green, in: RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle().inset(by: -7))
        }.buttonStyle(.plain)
    }
}
