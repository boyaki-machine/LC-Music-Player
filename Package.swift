// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "LCMP",
    platforms: [.macOS(.v14), .iOS(.v26)],
    products: [
        .executable(name: "LCMP", targets: ["LCMPApp"]),
        .library(name: "PlaybackCore", targets: ["PlaybackCore"]),
        .library(name: "LibraryCore", targets: ["LibraryCore"]),
        .library(name: "PlayerUI", targets: ["PlayerUI"]),
        .library(name: "ControlSurfaces", targets: ["ControlSurfaces"]),
    ],
    targets: [
        .systemLibrary(name: "CSQLite"),
        .target(name: "Localization"),
        .target(name: "AnalysisTransport"),
        .target(name: "AnalysisCore", dependencies: ["AnalysisTransport"]),
        .target(name: "LevelDSP", cSettings: [.unsafeFlags(["-O2"])]),
        .target(name: "AudioProcessingCore", dependencies: ["LevelDSP", "Localization"]),
        .target(name: "PreprocessingCore", dependencies: ["AudioProcessingCore", "LevelDSP", "CSQLite"]),
        .target(name: "PlaybackCore", dependencies: ["AnalysisCore", "PreprocessingCore", "AudioProcessingCore", "Localization"]),
        .target(name: "LibraryCore", dependencies: ["PlaybackCore", "PreprocessingCore", "AudioProcessingCore", "Localization"]),
        .target(name: "VisualizationKit"),
        .target(name: "ControlSurfaces", dependencies: ["Localization"]),
        .target(name: "PlayerUI", dependencies: ["PlaybackCore", "LibraryCore", "VisualizationKit", "AnalysisCore", "ControlSurfaces",
                                                 "AudioProcessingCore", "Localization"],
                resources: [.copy("Players/Kyouiku_Bangumi/Art")]),
        .executableTarget(name: "LCMPApp", dependencies: ["PlaybackCore", "LibraryCore", "PlayerUI", "Localization"]),
        .testTarget(name: "LocalizationTests", dependencies: ["Localization"]),
        .testTarget(name: "PreprocessingCoreTests", dependencies: ["PreprocessingCore", "AudioProcessingCore"]),
        .testTarget(name: "AudioProcessingCoreTests", dependencies: ["AudioProcessingCore", "PreprocessingCore"]),
        .testTarget(name: "LibraryCoreTests", dependencies: ["LibraryCore", "PlaybackCore"]),
        .testTarget(name: "AnalysisCoreTests", dependencies: ["AnalysisCore", "AnalysisTransport"]),
        .testTarget(name: "PlayerUITests", dependencies: ["PlayerUI", "Localization", "VisualizationKit", "PlaybackCore", "PreprocessingCore", "AnalysisCore"]),
        .testTarget(name: "ControlSurfacesTests", dependencies: ["ControlSurfaces", "Localization", "PlayerUI", "PlaybackCore"]),
        .testTarget(name: "PlaybackCoreTests", dependencies: ["PlaybackCore"],
                    resources: [.copy("Fixtures")]),
    ]
)
