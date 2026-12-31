#if os(macOS)
import AppKit
#endif
import SwiftUI
import LibraryCore
import Localization

#if os(macOS)
/// Fixed native button rectangles keep thin glyphs easy to click.
struct PlaylistRowActions: NSViewRepresentable {
    let name: String
    let canMoveUp: Bool
    let canMoveDown: Bool
    let canRemove: Bool
    let moveUp: () -> Void
    let moveDown: () -> Void
    let remove: () -> Void
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> ActionStrip {
        let stack = ActionStrip(frame: NSRect(x: 0, y: 0, width: 72, height: 32))
        for (index, symbol) in ["chevron.up", "chevron.down", "minus"].enumerated() {
            let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil)!, target: context.coordinator, action: #selector(Coordinator.clicked(_:)))
            button.image = button.image?.withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .regular))
            button.isBordered = false; button.setButtonType(.momentaryPushIn); button.tag = index
            button.contentTintColor = NSColor.white.withAlphaComponent(0.55)
            button.frame = NSRect(x: index * 24, y: 0, width: 24, height: 32)
            stack.addSubview(button)
        }
        return stack
    }
    func updateNSView(_ view: ActionStrip, context: Context) {
        context.coordinator.parent = self
        for (index, button) in view.subviews.compactMap({ $0 as? NSButton }).enumerated() {
            button.isEnabled = [canMoveUp, canMoveDown, canRemove][index]
            let label = [PlaylistRowLabels.up, PlaylistRowLabels.down, PlaylistRowLabels.remove][index](name)
            button.setAccessibilityLabel(label); button.toolTip = label
        }
    }
    final class ActionStrip: NSView {
        override var intrinsicContentSize: NSSize { NSSize(width: 72, height: 32) }
        override func layout() {
            super.layout()
            for (index, button) in subviews.enumerated() { button.frame = NSRect(x: index * 24, y: 0, width: 24, height: 32) }
        }
    }
    @MainActor final class Coordinator: NSObject {
        var parent: PlaylistRowActions
        init(_ parent: PlaylistRowActions) { self.parent = parent }
        @objc func clicked(_ sender: NSButton) {
            switch sender.tag {
            case 0: if parent.canMoveUp { parent.moveUp() }
            case 1: if parent.canMoveDown { parent.moveDown() }
            default: if parent.canRemove { parent.remove() }
            }
        }
    }
}

#endif

/// What the row buttons are called, on both platforms.
enum PlaylistRowLabels {
    static func up(_ name: String) -> String { localized("\(name)を上へ", "Move \(name) up") }
    static func down(_ name: String) -> String { localized("\(name)を下へ", "Move \(name) down") }
    static func remove(_ name: String) -> String { localized("\(name)をリストから外す", "Remove \(name) from the playlist") }
}

struct PlaylistTrackChoice: View {
    let name: String
    let added: Bool
    @Binding var selected: Bool
    var body: some View {
        Toggle(isOn: $selected) {
            HStack(spacing: 6) {
                OverflowTitle(name: name, help: name + "\n" + (added ? localized("このプレイリストに追加済みです。再度選ぶと重複して追加します。", "Already in this playlist. Choosing it again adds a duplicate.") : localized("このプレイリストに追加します。", "Adds it to this playlist.")))
                    .foregroundStyle(added ? Color.white.opacity(0.55) : Color.white.opacity(0.85))
                if added { Text(localized("追加済", "Added")).font(.ui(10)).foregroundStyle(Color(red: 0.65, green: 0.79, blue: 0.72)).fixedSize() }
            }
        }.toggleStyle(.checkbox)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(name + (added ? localized("、このプレイリストに追加済", ", already in this playlist") : ""))
    }
}

#if os(macOS)
/// A narrow bottom grip preserves the borderless glass window's shape.
struct ExtensionResizeHandle: NSViewRepresentable {
    var resize: (CGFloat) -> Void
    func makeNSView(context: Context) -> Grip { Grip() }
    func updateNSView(_ view: Grip, context: Context) {
        view.resize = resize
        view.setAccessibilityLabel(localized("拡張ウィンドウの高さ", "Extension window height"))
        view.setAccessibilityHelp(localized("上下にドラッグ、または上下キーで高さを変更します。", "Drag up or down, or press the up and down arrow keys, to change the height."))
        view.toolTip = localized("上下にドラッグして高さを変更", "Drag up or down to change the height")
    }

    final class Grip: NSView {
        var resize: (CGFloat) -> Void = { _ in }
        private var initialMouseY: CGFloat?
        private var initialHeight: CGFloat = 0
        override init(frame: NSRect) {
            super.init(frame: frame)
            setAccessibilityElement(true)
            setAccessibilityRole(.splitter)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override var acceptsFirstResponder: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeUpDown) }
        override func draw(_ dirtyRect: NSRect) {
            (window?.firstResponder === self ? NSColor.white.withAlphaComponent(0.55) : NSColor.white.withAlphaComponent(0.2)).setFill()
            NSBezierPath(roundedRect: NSRect(x: bounds.midX - 12, y: bounds.midY - 1, width: 24, height: 2), xRadius: 1, yRadius: 1).fill()
        }
        override func becomeFirstResponder() -> Bool { needsDisplay = true; return true }
        override func resignFirstResponder() -> Bool { needsDisplay = true; return true }
        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            window.makeFirstResponder(self)
            initialHeight = window.frame.height
            initialMouseY = window.convertPoint(toScreen: event.locationInWindow).y
        }
        override func mouseDragged(with event: NSEvent) {
            guard let window, let initialMouseY else { return }
            resize(initialHeight + initialMouseY - window.convertPoint(toScreen: event.locationInWindow).y)
        }
        override func mouseUp(with event: NSEvent) { initialMouseY = nil }
        override func keyDown(with event: NSEvent) {
            switch event.keyCode {
            case 126: changeHeight(-20)
            case 125: changeHeight(20)
            default: super.keyDown(with: event)
            }
        }
        private func changeHeight(_ delta: CGFloat) { if let window { resize(window.frame.height + delta) } }
        override func accessibilityValue() -> Any? { window.map { NSNumber(value: Double($0.frame.height)) } }
        override func accessibilityPerformIncrement() -> Bool { changeHeight(20); return window != nil }
        override func accessibilityPerformDecrement() -> Bool { changeHeight(-20); return window != nil }
    }
}

/// The hit area stays native; only the scroller's visible knob is reduced.
struct RefinedScrollStyle: NSViewRepresentable {
    var revealID: UUID? = nil
    var rowIndex: Int? = nil
    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {
        view.revealID = revealID; view.rowIndex = rowIndex; view.configureLater()
    }
    final class Marker: NSView {
        var revealID: UUID?
        var rowIndex: Int?
        private var revealed: UUID?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); configureLater() }
        override func layout() { super.layout(); configureLater() }
        func configureLater() {
            DispatchQueue.main.async { [weak self] in
                guard let scroll = self?.enclosingScrollView else { return }
                scroll.drawsBackground = false
                scroll.autohidesScrollers = true
                if !(scroll.verticalScroller is FineScroller) {
                    let scroller = FineScroller(); scroller.scrollerStyle = .overlay
                    scroll.verticalScroller = scroller
                    scroll.scrollerStyle = .overlay
                }
                guard let self, let token = self.revealID, token != self.revealed,
                      let index = self.rowIndex, let document = scroll.documentView,
                      scroll.contentSize.height > 0, document.frame.height > 0 else { return }
                // Rows have a fixed 44pt height and 2pt spacing. Reveal once per opening,
                // after native layout, without competing with the user's scrolling.
                let y = max(0, min(document.frame.height - scroll.contentSize.height,
                                   CGFloat(index) * 46 + 22 - scroll.contentSize.height / 2))
                scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
                scroll.reflectScrolledClipView(scroll.contentView)
                self.revealed = token
            }
        }
    }
    final class FineScroller: NSScroller {
        override class var isCompatibleWithOverlayScrollers: Bool { true }
        override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}
        override func drawKnob() {
            let slot = rect(for: .knob)
            let knob = NSRect(x: slot.midX - 1.5, y: slot.minY + 1, width: 3, height: max(0, slot.height - 2))
            NSColor.white.withAlphaComponent(0.32).setFill()
            NSBezierPath(roundedRect: knob, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
}

#endif

struct PlayerGlassBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var body: some View {
        ZStack {
            GlassSurface(reducedTransparency: reduceTransparency)
            Color(red: 0.12, green: 0.13, blue: 0.14).opacity(reduceTransparency ? 1 : 0.65)
        }
    }
}
struct SoftGlassButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.ui(12)).padding(.horizontal, 9).padding(.vertical, 6)
            .foregroundStyle(Color(red: 0.79, green: 0.91, blue: 0.84).opacity(enabled ? 1 : 0.35))
            .background(.white.opacity(enabled ? (configuration.isPressed ? 0.13 : 0.07) : 0.03), in: RoundedRectangle(cornerRadius: 5))
    }
}
/// Icon and title close together on one line, so several buttons fit a row on a narrow iPhone.
/// The label fills the row's height, so a row fixed to its tallest button gives all of them one height.
struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }.lineLimit(1).fixedSize().frame(maxHeight: .infinity)
    }
}
/// Shuffle mode toggle. The pictogram glows softly like an LED while shuffle is on and stays
/// near-dark while playback follows the playlist order.
/// Hides or shows the songs already in the playlist on the add screen; lit while they are hidden.
struct HideAddedToggle: View {
    let isOn: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "eye.slash" : "eye").font(.ui(13, weight: .medium))
                .foregroundStyle(isOn ? ShuffleToggle.litColor : .white.opacity(0.45))
                .shadow(color: isOn ? ShuffleToggle.litColor.opacity(0.6) : .clear, radius: 4)
                .frame(width: 32, height: 28).contentShape(Rectangle()).padding(.vertical, -6)
        }.buttonStyle(.plain).help(localized("追加済みの曲を隠す", "Hide songs already added")).accessibilityLabel(localized("追加済みの曲を隠す", "Hide songs already added"))
            .accessibilityValue(isOn ? localized("オン", "On") : localized("オフ", "Off")).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A pictogram button lit like the shuffle LED while its mode is on (the source list's search and
/// selection), near-dark while off.
struct LEDToggle: View {
    let symbol: String
    let label: String
    let isOn: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.ui(13, weight: .medium))
                .foregroundStyle(isOn ? ShuffleToggle.litColor : .white.opacity(0.3))
                .shadow(color: isOn ? ShuffleToggle.litColor.opacity(0.6) : .clear, radius: 4)
                .frame(width: 32, height: 28).contentShape(Rectangle()).padding(.vertical, -6)
        }.buttonStyle(.plain).help(label).accessibilityLabel(label)
            .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct ShuffleToggle: View {
    static let litColor = Color(red: 0.62, green: 0.91, blue: 0.74)
    let isOn: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "shuffle").font(.ui(13, weight: .medium))
                .foregroundStyle(isOn ? Self.litColor : .white.opacity(0.3))
                .shadow(color: isOn ? Self.litColor.opacity(0.6) : .clear, radius: 4)
                // A 32×28pt hit area that does not make the header row taller.
                .frame(width: 32, height: 28).contentShape(Rectangle()).padding(.vertical, -6)
        }.buttonStyle(.plain).help(localized("ランダム再生", "Shuffle")).accessibilityLabel(localized("ランダム再生", "Shuffle"))
            .accessibilityValue(isOn ? localized("オン", "On") : localized("オフ", "Off")).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Sleep timer: a tap starts or stops it, a long press chooses how many songs to play.
/// Lit like the shuffle LED while it runs, with the songs left beside the moon.
struct SleepTimerToggle: View {
    let timer: SleepTimer?
    let count: Int
    let toggle: () -> Void
    let choose: (Int) -> Void
    @State private var choosing = false
    var body: some View {
        let isOn = timer != nil
        HStack(spacing: 2) {
            Image(systemName: isOn ? "moon.zzz.fill" : "moon.zzz").font(.ui(13, weight: .medium))
            if let timer { Text("\(timer.remainingSongs)").font(.ui(10, weight: .semibold)).monospacedDigit() }
        }
        .foregroundStyle(isOn ? ShuffleToggle.litColor : .white.opacity(0.3))
        .shadow(color: isOn ? ShuffleToggle.litColor.opacity(0.6) : .clear, radius: 4)
        .frame(minWidth: 32, minHeight: 28).contentShape(Rectangle()).padding(.vertical, -6)
        .onTapGesture(perform: toggle)
        .onLongPressGesture(minimumDuration: 0.5) { choosing = true }
        .popover(isPresented: $choosing, arrowEdge: .bottom) { choices }
        .help(localized("スリープタイマー（長押しで曲数を選ぶ）", "Sleep timer (press and hold to choose the number of songs)"))
        .accessibilityElement().accessibilityAddTraits(.isButton).accessibilityLabel(localized("スリープタイマー", "Sleep timer"))
        .accessibilityValue(timer.map { localized("オン、残り\($0.remainingSongs)曲", "On, \(songCount($0.remainingSongs)) left") } ?? localized("オフ、\(count)曲", "Off, \(songCount(count))"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityAction(.default, toggle)
        .accessibilityAction(named: localized("曲数を選ぶ", "Choose the number of songs")) { choosing = true }
    }
    private var choices: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(localized("再生する曲数", "Songs to play")).font(.ui(11)).foregroundStyle(.secondary).padding(.horizontal, 14).padding(.vertical, 6)
            ForEach(SleepTimer.choices, id: \.self) { value in
                Button { choosing = false; choose(value) } label: {
                    HStack {
                        Text(songCount(value))
                        Spacer(minLength: 24)
                        if value == (timer?.count ?? count) { Image(systemName: "checkmark").foregroundStyle(ShuffleToggle.litColor) }
                    }.padding(.horizontal, 14).frame(minHeight: 36).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(value == (timer?.count ?? count) ? .isSelected : [])
            }
        }
        .padding(.vertical, 6).frame(minWidth: 140)
        .presentationCompactAdaptation(.popover)
    }
}

/// Always-on display for watching the animation on a stand. Lit like an LED while the screen is
/// kept on; amber while it is on but released because the battery is low.
struct AlwaysOnToggle: View {
    static let heldBackColor = Color(red: 1, green: 0.74, blue: 0.32)
    let display: AlwaysOnDisplay
    var body: some View {
        let color: Color = display.keepsAwake ? ShuffleToggle.litColor : display.isHeldBackByBattery ? Self.heldBackColor : .white.opacity(0.3)
        Button { display.setRequested(!display.isRequested) } label: {
            Image(systemName: display.isRequested ? "sun.max.fill" : "sun.max").font(.ui(15, weight: .medium))
                .foregroundStyle(color)
                .shadow(color: display.isRequested ? color.opacity(0.6) : .clear, radius: 4)
                .frame(width: 44, height: 32).contentShape(Rectangle())
        }.buttonStyle(.plain).help(localized("常時表示", "Always-on display")).accessibilityLabel(localized("常時表示", "Always-on display"))
            .accessibilityValue(display.keepsAwake ? localized("オン", "On") : display.isHeldBackByBattery ? localized("電池残量が少ないため解除中", "Released because the battery is low") : localized("オフ", "Off"))
            .accessibilityAddTraits(display.isRequested ? .isSelected : [])
    }
}
