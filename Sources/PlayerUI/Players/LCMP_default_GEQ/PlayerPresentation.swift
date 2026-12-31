import Foundation
import Observation
import LibraryCore
import PlaybackCore
import VisualizationKit
import Localization

public enum ExtensionSection: String, CaseIterable {
    case playlist, source, visualization, settings

    public var title: String {
        switch self {
        case .playlist: localized("リスト", "Playlist")
        case .source: localized("音源", "Sources")
        case .visualization: localized("表示", "Display")
        case .settings: localized("設定", "Settings")
        }
    }
}

@Observable @MainActor
public final class PlayerPresentation {
    public var seekVisible = false {
        didSet { if seekVisible { scheduleSeekHide() } else { cancelSeekHide() } }
    }
    @ObservationIgnored private var seekHideTask: Task<Void, Never>?
    private let seekHideDelay: Duration
    public var volumeVisible = false {
        didSet {
            if volumeVisible { scheduleVolumeHide() }
            else { volumeTracking = false; cancelVolumeHide() }
        }
    }
    @ObservationIgnored private var volumeHideTask: Task<Void, Never>?
    private let volumeHideDelay: Duration
    @ObservationIgnored private var volumeTracking = false
    public private(set) var extensionVisible = false
    public var section: ExtensionSection = .playlist
    public var selectingFile = false
    /// The guide for a new listener. The host starts it once the library has been read.
    @ObservationIgnored public let guide: FirstRunGuide
    @ObservationIgnored public let visualizationDriver = VisualizationDriver()
    @ObservationIgnored public let ermineChorusDriver = ErmineChorusDriver()
    @ObservationIgnored public let puppetShowDriver = PuppetShowDriver()
    @ObservationIgnored public let radioCassetteDriver = RadioCassetteDriver()
    @ObservationIgnored private var serviceSequence = LCMPDefaultGEQServiceSequence()
    public private(set) var visualizationDesign: VisualizationDesign
    @ObservationIgnored private let preferences: any PreferenceStoring
    /// Hides the songs already in the playlist on the add screen. Off by default; the choice is kept.
    public private(set) var hidesAddedTracks: Bool
    static let hidesAddedTracksKey = "hideAddedTracks"
    /// The macOS extension window's chosen height, kept across launches. The layout still shrinks
    /// the window to fit a smaller screen without changing this value.
    @ObservationIgnored public private(set) var extensionHeight: CGFloat
    static let extensionHeightKey = "extensionHeight"
    /// Keeps the screen on while the animation is watched; nil where the screen has no auto-lock (the Mac).
    @ObservationIgnored public let alwaysOnDisplay: AlwaysOnDisplay?
    public var visualizationVisible = true {
        didSet {
            // Stop immediately, even if an ordered-out hosting view no longer updates.
            if !visualizationVisible { stopVisualizations() }
        }
    }
    public init(seekHideDelay: Duration = .seconds(2), volumeHideDelay: Duration = .seconds(15),
                preferences: any PreferenceStoring = UserDefaults.standard, alwaysOnDisplay: AlwaysOnDisplay? = nil) {
        self.seekHideDelay = seekHideDelay; self.volumeHideDelay = volumeHideDelay
        self.alwaysOnDisplay = alwaysOnDisplay
        self.preferences = preferences
        guide = FirstRunGuide(preferences: preferences)
        visualizationDesign = (preferences.object(forKey: VisualizationDesign.preferenceKey) as? String)
            .flatMap(VisualizationDesign.init(rawValue:)) ?? .fluorescentLED
        hidesAddedTracks = preferences.bool(forKey: Self.hidesAddedTracksKey)
        extensionHeight = Self.validExtensionHeight(preferences.object(forKey: Self.extensionHeightKey))
    }
    /// A missing, non-numeric, non-finite or too small stored value falls back to the default height.
    static func validExtensionHeight(_ stored: Any?) -> CGFloat {
        guard let number = stored as? NSNumber else { return WindowLayout.extensionSize.height }
        let height = CGFloat(number.doubleValue)
        return height.isFinite && height >= WindowLayout.minimumExtensionHeight ? height : WindowLayout.extensionSize.height
    }
    public func setExtensionHeight(_ height: CGFloat) {
        guard height != extensionHeight else { return }
        extensionHeight = height
        preferences.set(Double(height), forKey: Self.extensionHeightKey)
    }
    public func setHidesAddedTracks(_ hides: Bool) {
        hidesAddedTracks = hides
        preferences.set(hides, forKey: Self.hidesAddedTracksKey)
    }
    var activeVisualizationDriver: any PlayerVisualizationDriver { driver(for: visualizationDesign) }
    /// Views currently showing the visualization. Turning an iPhone replaces the player view, and
    /// the new view can appear before the old one disappears; only the last one to leave stops the drawing.
    @ObservationIgnored private var visualizationHosts = 0
    func visualizationHostAppeared() { visualizationHosts += 1 }
    /// Returns true when no view shows the visualization any more.
    func visualizationHostDisappeared() -> Bool {
        visualizationHosts = max(0, visualizationHosts - 1)
        return visualizationHosts == 0
    }
    private func driver(for design: VisualizationDesign) -> any PlayerVisualizationDriver {
        switch design {
        case .fluorescentLED: visualizationDriver
        case .ermineChorus: ermineChorusDriver
        case .puppetShow: puppetShowDriver
        case .radioCassette: radioCassetteDriver
        }
    }
    /// Changes only the drawing. The previous design's clock stops at once; the view starts the new one.
    public func setVisualizationDesign(_ design: VisualizationDesign) {
        guard design != visualizationDesign else { return }
        driver(for: visualizationDesign).synchronize(activity: .inactive, visible: false)
        visualizationDesign = design
        preferences.set(design.rawValue, forKey: VisualizationDesign.preferenceKey)
    }
    private func stopVisualizations() {
        for design in VisualizationDesign.allCases { driver(for: design).synchronize(activity: .inactive, visible: false) }
    }
    private func cancelVolumeHide() { volumeHideTask?.cancel(); volumeHideTask = nil }
    public func volumeInteraction() { scheduleVolumeHide() }
    public func trackVolume(_ tracking: Bool) {
        volumeTracking = tracking
        if tracking { cancelVolumeHide() } else { scheduleVolumeHide() }
    }
    private func scheduleVolumeHide() {
        cancelVolumeHide()
        guard volumeVisible, !volumeTracking else { return }
        let delay = volumeHideDelay
        volumeHideTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.volumeVisible = false
        }
    }
    public func cancelSeekHide() { seekHideTask?.cancel(); seekHideTask = nil }
    public func scheduleSeekHide() {
        cancelSeekHide()
        guard seekVisible else { return }
        let delay = seekHideDelay
        seekHideTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.seekVisible = false
        }
    }
    /// Also closes the volume popup: on a touch screen nothing else closes it, and it would cover the visualization.
    public func toggleExtension() {
        volumeVisible = false
        extensionVisible.toggle()
        if extensionVisible { section = .playlist }
    }
    public func closeOverlays() { volumeVisible = false; seekVisible = false }
    /// A press of an LED button, after its action. Any press ends a running lamp test; the service sequence
    /// starts the shown design's service test, where it has one.
    func pressed(_ control: LCMPDefaultGEQControl, now: Double = VisualizationClock.now()) {
        visualizationDriver.endLampTest()
        guard let tested = activeVisualizationDriver as? LCMPServiceTesting else { serviceSequence.reset(); return }
        if serviceSequence.press(control, now: now) { tested.startServiceTest() }
    }
}
