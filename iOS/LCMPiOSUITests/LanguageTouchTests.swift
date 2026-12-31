import XCTest

/// The language chosen in the settings changes the screen at once, and the buttons still fit in English.
@MainActor final class LanguageTouchTests: XCTestCase {
    func testChoosingEnglishChangesTheScreenAtOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lcmp-uitest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let app = XCUIApplication()
        app.launchArguments = ["-appLanguage", "ja", "-firstRunGuide", "finished", "-LCMPLibraryFile", folder.appendingPathComponent("library.json").path]
        app.launch()
        defer { app.terminate() }
        let settings = app.buttons["設定"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        choose("English", in: app)
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 5), "The tabs are not in English.")
        XCTAssertFalse(app.buttons["設定"].exists)
        XCTAssertTrue(app.buttons["Next"].firstMatch.exists, "The player's buttons are not in English.")
        snapshot("settings")
        app.buttons["Sources"].firstMatch.tap()
        let buttons = ["Files", "Folder", "Music"].map { app.buttons[$0].firstMatch }
        for button in buttons { XCTAssertTrue(button.waitForExistence(timeout: 5) && button.isHittable, "\(button) is missing.") }
        XCTAssertLessThan(buttons[2].frame.maxX, app.frame.maxX)
        snapshot("sources")
        app.buttons["Display"].firstMatch.tap(); snapshot("display")
        app.buttons["Playlist"].firstMatch.tap(); snapshot("playlist")
        app.buttons["Manage"].firstMatch.tap(); snapshot("manage")
        app.buttons["Settings"].firstMatch.tap()
        // Leaves the simulator as it was for the next run.
        choose("Automatic", in: app)
    }
    private func choose(_ title: String, in app: XCUIApplication) {
        let picker = app.descendants(matching: .any)["appLanguage"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5))
        picker.tap()
        let item = app.buttons[title].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), "\(title) is not offered.")
        item.tap()
    }
    private func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name; attachment.lifetime = .keepAlways
        add(attachment)
    }
}
