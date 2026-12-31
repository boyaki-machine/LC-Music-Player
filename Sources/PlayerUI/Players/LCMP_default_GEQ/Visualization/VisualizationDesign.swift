import AnalysisCore
import AudioProcessingCore
import VisualizationKit
import Localization

/// Visualizations this player UI can show in its animation area. Switching keeps the controls,
/// playback and volume unchanged; only the drawing and its driver change.
public enum VisualizationDesign: String, CaseIterable, Sendable {
    case fluorescentLED
    case ermineChorus
    case puppetShow
    case radioCassette

    static let preferenceKey = "visualizationDesign"

    public var title: String {
        switch self {
        case .fluorescentLED: localized("Last Century イコライザー", "Last Century Equalizer")
        case .ermineChorus: localized("MICRIGAIKE コジョーズ", "MICRIGAIKE Kojoes")
        case .puppetShow: localized("教育番組", "Educational TV")
        case .radioCassette: localized("Last Century ラジカセ", "Last Century Boombox")
        }
    }

    /// The line under the title on the selection card (up to two lines).
    public var tagline: String {
        switch self {
        case .fluorescentLED: localized("1990年代の懐かしさをお届け", "Bringing back the feel of the 1990s")
        // Break after the comma rather than in the middle of a word.
        case .ermineChorus: localized("山上の素敵な秘湯では、\n毎晩オコジョ達がステージを開くらしい...", "At a secret mountain hot spring,\nstoats take the stage every night...")
        case .puppetShow: localized("思ってたのと違うけど、これはこれで味がある。絵心が欲しい...", "Not what I pictured, but it has charm. If only I could draw...")
        case .radioCassette: localized("カセットテープで聞いた、あの頃のワクワクを再び。", "Relive the thrill of listening on cassette tape.")
        }
    }

    /// All designs read the same 16 bands, so switching never re-subscribes the audio analysis.
    public static var configuration: AnalysisConfiguration { LCMPDefaultGEQ.configuration }
}

/// The lifecycle contract every visualization driver of this player UI follows (see the developer guide).
@MainActor protocol PlayerVisualizationDriver: AnyObject {
    func synchronize(activity: VisualizationActivity, visible: Bool)
    func receive(_ frame: AnalysisFrame)
    /// The beats and lead vocal of the track being played, when known before playback; nil otherwise.
    func receive(trackMap: TrackMap?)
    func reset()
}

extension PlayerVisualizationDriver {
    /// Designs that do not follow the beat or the vocal ignore the map.
    func receive(trackMap: TrackMap?) {}
}

extension VisualizationDriver: PlayerVisualizationDriver {}

extension AnalysisFrame {
    /// The host time to show this frame at: when its sound is estimated to be heard, or `now` where
    /// that time is unknown or cannot be right.
    func showTime(now: Double) -> Double {
        guard let at = timing.estimatedPresentationHostTime, at.isFinite, abs(at - now) <= 2 else { return now }
        return at
    }
}
