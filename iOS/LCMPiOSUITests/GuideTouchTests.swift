import XCTest

/// The guide for a new listener, from its first panel to the last, pressing only what it speaks of.
@MainActor final class GuideTouchTests: XCTestCase {
    private var folder: URL!
    private var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("lcmp-uitest-\(UUID().uuidString)")
        let music = folder.appendingPathComponent("Night Drive")
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        for name in ["Highway", "Rain", "Lighthouse"] { try Self.silence.write(to: music.appendingPathComponent("\(name).wav")) }
        app = XCUIApplication()
    }
    override func tearDown() async throws {
        app?.terminate()
        XCUIDevice.shared.orientation = .portrait
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    func testPortraitInJapanese() {
        launch("ja", step: 0)
        follow(Words(start: "はじめる", sources: "音源", files: "ファイル", playlist: "リスト", add: "曲を追加", chosen: "選んだ1曲を追加", playList: "このリストを再生",
                     display: "表示", design: "Last Century ラジカセ", close: "閉じる"), menuFirst: false, name: "ja-portrait")
    }
    func testLandscapeInEnglishWithTheExtensionClosed() {
        XCUIDevice.shared.orientation = .landscapeLeft
        launch("en", step: 0, "-LCMPExtension", "NO")
        follow(Words(start: "Start", sources: "Sources", files: "Files", playlist: "Playlist", add: "Add Songs", chosen: "Add 1 song", playList: "Play This List",
                     display: "Display", design: "Last Century Boombox", close: "Close"), menuFirst: true, name: "en-landscape")
    }
    /// Seen again from the settings: nothing has to be done again, and it can be ended.
    func testAReplayFromTheSettingsPassesWithNext() {
        launch("en", step: nil, "-LCMPImportPaths", folder.appendingPathComponent("Night Drive").path)
        button("Settings").tap()
        let restart = app.buttons["Restart the guide"].firstMatch
        for _ in 0..<4 where !(restart.exists && restart.isHittable) { app.swipeUp() }
        restart.tap()
        button("Start").tap()
        for number in 1...5 {
            XCTAssertTrue(app.descendants(matching: .any)["Step \(number) of 5"].firstMatch.waitForExistence(timeout: 5), "Step \(number) is missing.")
            XCTAssertTrue(app.buttons["End"].firstMatch.exists)
            checkPanel(); snapshot("replay-\(number)")
            button("Next step").tap()
        }
        button("Close").tap()
        XCTAssertTrue(panelLeaves())
    }
    func testWithoutSongsItExplainsAndCanWait() {
        launch("en", step: 1)
        button("Sources").tap()
        button("No songs yet?").tap()
        checkPanel(); snapshot("no-songs")
        button("Continue Later").tap()
        XCTAssertTrue(panelLeaves())
        snapshot("later")
    }

    private struct Words { let start, sources, files, playlist, add, chosen, playList, display, design, close: String }
    private func follow(_ words: Words, menuFirst: Bool, name: String) {
        checkPanel(); snapshot("\(name)-0")
        button(words.start).tap()
        if menuFirst { checkPanel(); snapshot("\(name)-1-menu"); button("Menu").tap() }
        checkPanel(); snapshot("\(name)-1")
        button(words.sources).tap()
        checkPanel(); snapshot("\(name)-1-sources")
        button(words.files).tap()
        // Registered: still on the source tab, and the way goes on to the playlist.
        XCTAssertTrue(text(containing: "“\(words.playlist)”", or: "「\(words.playlist)」").waitForExistence(timeout: 20))
        snapshot("\(name)-2")
        button(words.playlist).tap()
        checkPanel(); snapshot("\(name)-2-list")
        button(words.add).tap()
        // The first group is open, so the songs are in sight.
        let song = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Rain'")).firstMatch
        XCTAssertTrue(song.waitForExistence(timeout: 5) && song.isHittable, "The songs are hidden in a closed group.")
        checkPanel(); snapshot("\(name)-2-choices")
        song.tap()
        button(words.chosen).tap()
        checkPanel(); snapshot("\(name)-3")
        button(words.playList).tap()
        let panel = app.descendants(matching: .any)["guidePanel"].firstMatch
        XCTAssertTrue(text(containing: "animation", or: "アニメーション").waitForExistence(timeout: 20), "Playing did not move the guide on.")
        snapshot("\(name)-4")
        // The animation is above the panel in portrait and at its left in landscape.
        let window = app.windows.firstMatch.frame, landscape = window.width > window.height
        app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            .withOffset(landscape ? CGVector(dx: window.width * 0.25, dy: window.height * 0.35) : CGVector(dx: window.width / 2, dy: button(words.playlist).frame.minY - 180)).tap()
        XCTAssertTrue(text(containing: "“\(words.display)”", or: "「\(words.display)」").waitForExistence(timeout: 5), "The seek bar did not move the guide on.")
        snapshot("\(name)-5")
        button(words.display).tap()
        snapshot("\(name)-5-designs")
        // The last card lies under the panel until it is scrolled out.
        let card = app.buttons[words.design].firstMatch
        for _ in 0..<8 where !(card.exists && card.isHittable && card.frame.maxY <= panel.frame.minY) {
            // From the list itself: the panel takes the touches on it.
            let start = app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: panel.frame.midX, dy: panel.frame.minY - 15))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -90)), withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        XCTAssertLessThanOrEqual(card.frame.maxY, panel.frame.minY, "The last design stays under the panel.")
        card.tap()
        button(words.close).tap()
        XCTAssertTrue(panelLeaves())
        snapshot("\(name)-end")
    }
    private func launch(_ language: String, step: Int?, _ more: String...) {
        app.launchArguments = ["-appLanguage", language, "-LCMPLibraryFile", folder.appendingPathComponent("library.json").path,
                               "-LCMPPickedPaths", folder.appendingPathComponent("Night Drive").path,
                               "-visualizationDesign", "fluorescentLED"] + more
        // The arguments answer for the stored progress, whatever an earlier run left.
        app.launchArguments += ["-firstRunGuide", step.map(String.init) ?? "finished"]
        app.launch()
    }
    private func button(_ label: String) -> XCUIElement {
        let button = app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 20), "\(label) is missing.")
        return button
    }
    private func text(containing first: String, or second: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "identifier == 'guideText' AND (label CONTAINS %@ OR label CONTAINS %@)", first, second)).firstMatch
    }
    /// The panel is on screen and does not cover the player's buttons.
    private func checkPanel() {
        let panel = app.descendants(matching: .any)["guidePanel"].firstMatch
        XCTAssertTrue(panel.waitForExistence(timeout: 20), "The guide is missing.")
        let menu = app.buttons.matching(NSPredicate(format: "label IN {'Menu', 'メニュー'}")).firstMatch
        XCTAssertTrue(app.windows.firstMatch.frame.contains(panel.frame), "\(panel.frame)")
        XCTAssertFalse(panel.frame.intersects(menu.frame), "The panel \(panel.frame) covers the buttons \(menu.frame).")
    }
    private func panelLeaves() -> Bool { app.descendants(matching: .any)["guidePanel"].firstMatch.waitForNonExistence(timeout: 5) }
    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 30 seconds of silence: 8 kHz, 16-bit mono WAV.
    private static let silence: Data = {
        func bytes<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
        let size = 8_000 * 2 * 30
        var data = Data("RIFF".utf8); data += bytes(UInt32(36 + size)); data += Data("WAVEfmt ".utf8)
        data += bytes(UInt32(16)); data += bytes(UInt16(1)); data += bytes(UInt16(1))
        data += bytes(UInt32(8_000)); data += bytes(UInt32(16_000)); data += bytes(UInt16(2)); data += bytes(UInt16(16))
        data += Data("data".utf8); data += bytes(UInt32(size)); data += Data(count: size)
        return data
    }()
}
