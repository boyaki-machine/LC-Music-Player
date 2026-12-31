import Foundation
import AudioProcessingCore
import Localization

public enum PlaybackState: Equatable, Sendable {
    case empty, ready, playing, paused, stopped, finished, failed
}

public enum PlaybackError: LocalizedError, Equatable, Sendable {
    case unsupportedFormat
    case inaccessibleFile
    case loadingFailed(String)
    case playbackFailed(String)
    /// The output's format differs from the one the track's levels were measured for: the output is
    /// another device, or is still changing to one. Preparing the track again measures it for the new output.
    case outputChanged

    public var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            localized("対応していない音源形式です。MP3、M4A、WAV、AIFF、FLACを選択してください。", "This audio format is not supported. Choose MP3, M4A, WAV, AIFF or FLAC.")
        case .inaccessibleFile:
            localized("音楽ファイルにアクセスできません。ファイルの場所とアクセス権を確認してください。", "The music file cannot be accessed. Check its location and permissions.")
        case .loadingFailed(let reason):
            localized("音楽ファイルを読み込めませんでした。\(reason)", "The music file could not be loaded. \(reason)")
        case .playbackFailed(let reason):
            localized("再生できませんでした。\(reason)", "Could not play. \(reason)")
        case .outputChanged:
            localized("再生できませんでした。出力形式が変わりました。再生を準備し直してください。", "Could not play. The output format changed. Please prepare playback again.")
        }
    }

    /// A playback error for any error: a change of the output keeps its own case.
    public init(_ error: any Error) {
        if let error = error as? PlaybackError { self = error }
        else if (error as? AudioProcessingFailure) == .outputChanged { self = .outputChanged }
        else { self = .playbackFailed(error.localizedDescription) }
    }
}

public enum SupportedAudio {
    public static let extensions = ["mp3", "m4a", "wav", "aif", "aiff", "flac"]
    /// Songs of the iPhone's Music library: `ipod-library://item/item.<ext>?id=<persistent ID>`.
    /// Core Audio reads them like files.
    public static let mediaLibraryScheme = "ipod-library"

    public static func accepts(_ url: URL) -> Bool {
        (url.isFileURL || url.scheme == mediaLibraryScheme) && extensions.contains(url.pathExtension.lowercased())
    }
}
