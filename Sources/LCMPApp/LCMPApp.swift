// The macOS app. The iPhone app lives in iOS/ and links the shared libraries instead.
#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers
import PlaybackCore
import LibraryCore
import PlayerUI
import OSLog
import Localization

@main
@MainActor
enum LCMPApp {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        app.run()
        withExtendedLifetime(delegate) {}
    }
}

final class PlayerWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
    private let playback = PlaybackController()
    private lazy var library = LibraryController(playback: playback, preprocessingEnabled: true, playlistPreprocessingEnabled: true, preprocessor: AudioPreprocessor(cache: .application), tagReader: AssetTagReader())
    private let presentation = PlayerPresentation()
    /// Restores each output device's app volume; the Mac's system volume is never written.
    private var deviceVolume: DeviceVolumeMemory?
    private var mainWindow: NSWindow!
    private var extensionWindow: NSWindow!
    private let acknowledgements = AcknowledgementsWindowController()
    private var arranging = false
    private var activePanel: NSSavePanel?
    private let shutdownLog = Logger.shutdown
    private var quitRequestedAt: ContinuousClock.Instant?
    private var editingShortcuts: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        mainWindow = makeWindow(size: WindowLayout.mainSize, title: "LCMP")
        extensionWindow = makeWindow(size: WindowLayout.extensionSize, title: "LCMP")
        mainWindow.contentView = NSHostingView(rootView: PlayerView(playback: playback, presentation: presentation, library: library,
                                            chooseFile: chooseFile, toggleExtension: toggleExtension))
        extensionWindow.contentView = NSHostingView(rootView: ExtensionView(playback: playback, presentation: presentation, library: library, actions: LibraryActions(files: { [weak self] id in self?.selectSources(folder: false, target: id) }, folder: { [weak self] in self?.selectSources(folder: true) }, repair: { [weak self] id in self?.repairSource(id) }, importPlaylist: importPlaylist, exportPlaylist: exportPlaylist), resizeExtension: { [weak self] height in self?.resizeExtension(to: height) }, showAcknowledgements: { [weak self] in self?.acknowledgements.show() }))
        mainWindow.delegate = self
        extensionWindow.delegate = self
        mainWindow.center()
        applyLanguage()
        // Only the player's own windows: the open panel's window handles its own keys.
        editingShortcuts = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // Local monitors run on the main thread.
            nonisolated(unsafe) let event = event
            let handled = MainActor.assumeIsolated {
                guard let self, let window = event.window,
                      [self.mainWindow, self.extensionWindow, self.acknowledgements.window].contains(where: { $0 === window }) else { return false }
                return TextEditingCommands.perform(event, in: window) {
                    if window !== self.acknowledgements.window { self.library.undoRemoval() }
                }
            }
            return handled ? nil : event
        }
        deviceVolume = DeviceVolumeMemory(playback: playback, system: CoreAudioOutputVolume())
        library.restore()
        // The sleep timer ends the evening by quitting, which also releases the audio device.
        library.onSleepTimerFinished = { NSApp.terminate(nil) }
        showPlayer()
        presentation.guide.start(library: library)
    }
    private func makeWindow(size: CGSize, title: String) -> NSWindow {
        let window = PlayerWindow(contentRect: CGRect(origin: .zero, size: size),
                                  styleMask: [.borderless, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = title
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = false
        return window
    }
    private func arrange() {
        guard !arranging, let mainWindow, let screen = mainWindow.screen ?? NSScreen.main else { return }
        arranging = true
        defer { arranging = false }
        let frames = WindowLayout.frames(main: mainWindow.frame, visible: screen.visibleFrame, expanded: presentation.extensionVisible,
                                         extensionHeight: presentation.extensionHeight)
        mainWindow.setFrame(frames.main, display: true)
        extensionWindow.setFrame(frames.extensionWindow, display: true)
    }
    private func resizeExtension(to height: CGFloat) {
        guard presentation.extensionVisible, let screen = mainWindow.screen ?? NSScreen.main else { return }
        presentation.setExtensionHeight(WindowLayout.resizedExtensionHeight(height, main: mainWindow.frame, visible: screen.visibleFrame))
        arrange()
    }
    private func showPlayer() {
        if mainWindow.isMiniaturized { mainWindow.deminiaturize(nil) }
        arrange()
        mainWindow.makeKeyAndOrderFront(nil)
        setVisualizationVisible(true)
        if presentation.extensionVisible { mainWindow.addChildWindow(extensionWindow, ordered: .above); extensionWindow.orderFront(nil) }
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func toggleExtension() {
        presentation.toggleExtension()
        if presentation.extensionVisible {
            library.refreshAvailability()
            arrange()
            mainWindow.addChildWindow(extensionWindow, ordered: .above)
            extensionWindow.makeKeyAndOrderFront(nil)
        } else {
            mainWindow.removeChildWindow(extensionWindow)
            extensionWindow.orderOut(nil)
            mainWindow.makeKeyAndOrderFront(nil)
        }
    }
    func windowDidMove(_ notification: Notification) {
        if notification.object as? NSWindow === mainWindow { arrange() }
    }
    func applicationDidChangeScreenParameters(_ notification: Notification) { arrange() }
    func windowWillMiniaturize(_ notification: Notification) { extensionWindow.orderOut(nil); presentation.closeOverlays(); setVisualizationVisible(false) }
    func windowDidDeminiaturize(_ notification: Notification) { showPlayer() }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        guard notification.object as? NSWindow === mainWindow else { return }
        setVisualizationVisible(WindowLayout.showsVisualization(isVisible: mainWindow.isVisible, isMiniaturized: mainWindow.isMiniaturized,
                                                                occlusion: mainWindow.occlusionState))
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === extensionWindow { if presentation.extensionVisible { toggleExtension() }; return false }
        extensionWindow.orderOut(nil)
        setVisualizationVisible(false)
        presentation.closeOverlays()
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { showPlayer(); return true }
    func windowDidResignKey(_ notification: Notification) {
        if notification.object as? NSWindow === mainWindow { presentation.volumeVisible = false; presentation.scheduleSeekHide() }
    }
    func applicationDidResignActive(_ notification: Notification) { presentation.volumeVisible = false; presentation.scheduleSeekHide() }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        shutdownLog.notice("Application accepted termination request")
        activePanel?.cancel(nil)
        presentation.closeOverlays()
        setVisualizationVisible(false)
        library.shutdown()
        return .terminateNow
    }
    func applicationWillTerminate(_ notification: Notification) {
        setVisualizationVisible(false)
        library.shutdown()
        if let quitRequestedAt { shutdownLog.notice("Application will terminate after \(String(describing: quitRequestedAt.duration(to: .now)), privacy: .public)") }
    }
    @objc private func quitPlayer() {
        quitRequestedAt = .now
        shutdownLog.notice("Quit command received")
        NSApp.terminate(self)
    }

    private func setVisualizationVisible(_ visible: Bool) {
        presentation.visualizationVisible = visible
        let configuration = visible ? LCMPDefaultGEQ.configuration : nil
        if playback.analysisConfiguration != configuration { playback.configureAnalysis(configuration) }
    }

    @objc private func chooseFile() { selectSources(folder: false) }
    private func selectSources(folder: Bool, target: UUID? = nil) {
        guard !presentation.selectingFile, library.canEdit else { return }
        presentation.selectingFile = true
        Task { @MainActor in
            defer { presentation.selectingFile = false; activePanel = nil }
            let panel = NSOpenPanel()
            activePanel = panel
            panel.title = folder ? localized("音楽フォルダを登録", "Add Music Folder") : localized("音楽ファイルを登録", "Add Music Files"); panel.prompt = localized("登録", "Add")
            panel.canChooseFiles = !folder; panel.canChooseDirectories = folder; panel.allowsMultipleSelection = !folder
            if !folder { panel.allowedContentTypes = SupportedAudio.extensions.compactMap { UTType(filenameExtension: $0) } }
            if await panel.beginSheetModal(for: presentation.extensionVisible ? extensionWindow : mainWindow) == .OK {
                await library.importFiles(panel.urls, into: target)
            }
        }
    }
    private func repairSource(_ id: UUID) {
        guard !presentation.selectingFile, library.canEdit else { return }
        presentation.selectingFile = true
        Task { @MainActor in
            defer { presentation.selectingFile = false; activePanel = nil }
            let panel = NSOpenPanel(); panel.title = localized("音源ファイルを選び直す", "Choose the Audio File Again"); panel.prompt = localized("選択", "Choose")
            activePanel = panel
            panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
            panel.allowedContentTypes = SupportedAudio.extensions.compactMap { UTType(filenameExtension: $0) }
            if await panel.beginSheetModal(for: extensionWindow) == .OK, let url = panel.url { library.repairTrack(id, using: url) }
        }
    }
    @objc private func importPlaylist() {
        guard !presentation.selectingFile, library.canEdit else { return }
        presentation.selectingFile = true
        Task { @MainActor in
            defer { presentation.selectingFile = false; activePanel = nil }
            let panel = NSOpenPanel(); panel.title = localized("M3U8を読み込む", "Import M3U8"); panel.canChooseDirectories = false
            activePanel = panel
            panel.allowedContentTypes = [UTType(filenameExtension: "m3u8") ?? .plainText]
            if await panel.beginSheetModal(for: presentation.extensionVisible ? extensionWindow : mainWindow) == .OK, let url = panel.url { await library.importM3U8(url) }
        }
    }
    private func exportPlaylist(_ id: UUID) {
        guard !presentation.selectingFile, library.canEdit, let list = library.playlist(id) else { return }
        presentation.selectingFile = true
        Task { @MainActor in
            defer { presentation.selectingFile = false; activePanel = nil }
            let panel = NSSavePanel(); panel.title = localized("M3U8を書き出す", "Export M3U8")
            activePanel = panel
            panel.allowedContentTypes = [UTType(filenameExtension: "m3u8") ?? .plainText]
            panel.nameFieldStringValue = list.name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_") + ".m3u8"
            if await panel.beginSheetModal(for: extensionWindow) == .OK, let url = panel.url {
                await library.exportM3U8(id, to: url) { count in await Self.askOutsidePaths(count, for: self.extensionWindow) }
            }
        }
    }
    /// Files outside the list's folder would reveal the user name as full paths; the file name alone is the default.
    private static func askOutsidePaths(_ count: Int, for window: NSWindow) async -> M3U8OutsidePaths? {
        let alert = NSAlert()
        alert.messageText = M3U8OutsidePaths.question(count: count)
        alert.informativeText = M3U8OutsidePaths.explanation
        let choices: [M3U8OutsidePaths] = [.fileName, .fullPath]
        for choice in choices { alert.addButton(withTitle: choice.label) }
        alert.addButton(withTitle: localized("キャンセル", "Cancel")).keyEquivalent = "\u{1b}"
        let index = await alert.beginSheetModal(for: window).rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return choices.indices.contains(index) ? choices[index] : nil
    }
    @objc private func playPause() { library.togglePlayPause() }
    @objc private func stopPlayback() { library.stop() }
    @objc private func toggleSeek() { mainWindow.makeKeyAndOrderFront(nil); presentation.seekVisible.toggle() }
    @objc private func toggleVolume() { mainWindow.makeKeyAndOrderFront(nil); presentation.volumeVisible.toggle() }
    @objc private func closePlayer() {
        if NSApp.keyWindow === acknowledgements.window { acknowledgements.window?.performClose(nil) }
        else { mainWindow.performClose(nil) }
    }
    @objc private func minimizePlayer() { mainWindow.miniaturize(nil) }
    @objc private func revealPlayer() { showPlayer() }
    /// The standard panel with the full name and the one dotted version; an empty `version`
    /// drops the panel's parenthesized CFBundleVersion.
    @objc private func showAbout() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.applicationName: AppVersion.displayName,
                                                     .applicationVersion: AppVersion.text(), .version: ""])
    }
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(chooseFile), #selector(importPlaylist): return !presentation.selectingFile && library.canEdit
        case #selector(playPause): return library.canPlay
        case #selector(stopPlayback): return playback.canStop || library.isPreparing
        default: return true
        }
    }
    /// The menus and window titles are AppKit's own copies of the text, so they are made again on a change.
    private func applyLanguage() {
        withObservationTracking {
            installMenus()
            extensionWindow.title = localized("LCMP 拡張", "LCMP Extension")
            acknowledgements.updateTitle()
        } onChange: { [weak self] in
            // Called before the new value is stored.
            Task { @MainActor in self?.applyLanguage() }
        }
    }
    private func installMenus() {
        let bar = NSMenu()
        func menu(_ title: String, items: [(String, Selector, String)]) {
            let root = NSMenuItem(); root.title = title
            let submenu = NSMenu(title: title)
            for (name, action, key) in items {
                let item = NSMenuItem(title: name, action: action, keyEquivalent: key)
                item.target = self
                submenu.addItem(item)
            }
            root.submenu = submenu; bar.addItem(root)
        }
        menu("LCMP", items: [(localized("LCMPについて", "About LCMP"), #selector(showAbout), ""), (localized("LCMPを終了", "Quit LCMP"), #selector(quitPlayer), "q")])
        bar.items.last?.submenu?.insertItem(.separator(), at: 1)
        menu(localized("ファイル", "File"), items: [(localized("音楽ファイルを登録…", "Add Music Files…"), #selector(chooseFile), "o"), (localized("M3U8を読み込む…", "Import M3U8…"), #selector(importPlaylist), "i"), (localized("閉じる", "Close"), #selector(closePlayer), "w")])
        menu(localized("再生", "Playback"), items: [(localized("再生／一時停止", "Play/Pause"), #selector(playPause), " "), (localized("停止", "Stop"), #selector(stopPlayback), ".")])
        bar.items.last?.submenu?.items.first?.keyEquivalentModifierMask = []
        menu(localized("表示", "View"), items: [(localized("シークバー", "Seek Bar"), #selector(toggleSeek), "s"), (localized("音量", "Volume"), #selector(toggleVolume), "u"), (localized("拡張画面", "Extension"), #selector(toggleExtension), "e")])
        menu(localized("ウィンドウ", "Window"), items: [(localized("最小化", "Minimize"), #selector(minimizePlayer), "m"), (localized("プレイヤーを表示", "Show Player"), #selector(revealPlayer), "0")])
        NSApp.mainMenu = bar
    }
}
#else
@main
enum LCMPApp {
    static func main() {}
}
#endif
