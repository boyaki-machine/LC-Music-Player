#if os(macOS)
import AppKit
import Foundation
import SwiftUI
import Testing
import PlaybackCore
import LibraryCore
@testable import PlayerUI

@Suite(.serialized) @MainActor struct ExtensionTabIconTests {
    @Test func meterIconFollowsTheAppIconMeter() {
        let layout = ScreenMeterIcon.layout(in: CGSize(width: 14.3, height: 11))
        #expect(layout.cells.count == ScreenMeterIcon.levels.count * ScreenMeterIcon.segments)
        #expect(layout.cells.filter(\.lit).count == ScreenMeterIcon.levels.reduce(0, +))
        // Cells sit inside the frame line and never touch each other.
        let inside = layout.frame.insetBy(dx: layout.lineWidth / 2, dy: layout.lineWidth / 2)
        for (index, cell) in layout.cells.enumerated() {
            #expect(inside.contains(cell.rect))
            for other in layout.cells[(index + 1)...] { #expect(!cell.rect.intersects(other.rect)) }
        }
        // Each column lights from the bottom, like a level meter.
        for column in 0..<ScreenMeterIcon.levels.count {
            let cells = layout.cells[(column * ScreenMeterIcon.segments)..<((column + 1) * ScreenMeterIcon.segments)]
            let lowestUnlit = cells.filter { !$0.lit }.map(\.rect.maxY).max() ?? -.infinity
            #expect(cells.filter(\.lit).allSatisfy { $0.rect.minY > lowestUnlit })
        }
    }

    @Test func everyTabIconDrawsAndTheMeterKeepsUnlitCellsFaint() throws {
        for section in ExtensionSection.allCases {
            let host = NSHostingView(rootView: ExtensionTabIcon(section: section, size: 22)
                .foregroundStyle(.white).frame(width: 40, height: 30).background(Color.black))
            host.frame = CGRect(x: 0, y: 0, width: 40, height: 30)
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            var bright = 0
            for x in 0..<rep.pixelsWide { for y in 0..<rep.pixelsHigh where (rep.colorAt(x: x, y: y)?.whiteComponentOrRed ?? 0) > 0.5 { bright += 1 } }
            #expect(bright > rep.pixelsWide * rep.pixelsHigh / 40, "\(section) icon is not visible")
            if section == .visualization {
                // Compare the centres of a lit and an unlit cell, measured in the icon's own frame.
                let scale = CGFloat(rep.pixelsWide) / host.bounds.width
                let iconSize = CGSize(width: 22 * 1.3, height: 22)
                let origin = CGPoint(x: (40 - iconSize.width) / 2, y: (30 - iconSize.height) / 2)
                let layout = ScreenMeterIcon.layout(in: iconSize)
                func level(_ cell: ScreenMeterIcon.Cell) -> CGFloat {
                    let point = CGPoint(x: origin.x + cell.rect.midX, y: origin.y + cell.rect.midY)
                    return rep.colorAt(x: Int(point.x * scale), y: Int(point.y * scale))?.whiteComponentOrRed ?? 0
                }
                let lit = layout.cells.first(where: \.lit), unlit = layout.cells.first(where: { !$0.lit })
                let pair = try #require(lit.flatMap { lit in unlit.map { (lit, $0) } })
                #expect(level(pair.0) > 0.8)
                #expect(level(pair.1) > 0.1 && level(pair.1) < 0.45)
            }
        }
    }

    @Test func iconsBesideTitlesKeepTheTabRowHeight() async throws {
        let playback = PlaybackController()
        let library = LibraryController(playback: playback, store: TabStore(), preferences: MemoryPreferences())
        defer { library.shutdown() }
        let presentation = PlayerPresentation()
        let actions = LibraryActions(files: { _ in }, folder: {}, repair: { _ in }, importPlaylist: {}, exportPlaylist: { _ in })
        let host = NSHostingView(rootView: ExtensionView(playback: playback, presentation: presentation, library: library, actions: actions))
        host.frame = CGRect(origin: .zero, size: WindowLayout.extensionSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        defer { window.orderOut(nil); window.contentView = nil }
        for section in ExtensionSection.allCases {
            presentation.section = section
            host.layoutSubtreeIfNeeded(); host.display()
            try await Task.sleep(for: .milliseconds(60))
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let scale = CGFloat(rep.pixelsWide) / host.bounds.width
            // The selected underline stays where the text-only tabs had it (36pt from the top).
            let index = CGFloat(ExtensionSection.allCases.firstIndex(of: section) ?? 0)
            let tabWidth = (host.bounds.width - 24 - 30) / 4
            let x = Int((12 + index * (tabWidth + 10) + tabWidth / 2) * scale)
            let rows = (0..<Int(60 * scale)).filter { y in
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                return color.greenComponent > 0.7 && color.redComponent < 0.75 && color.greenComponent - color.redComponent > 0.1
            }
            let underline = try #require(rows.first, "\(section) underline not found")
            #expect(abs(CGFloat(underline) / scale - 36) <= 1, "\(section) underline at \(CGFloat(underline) / scale)pt")
            if let directory = ProcessInfo.processInfo.environment["LCMP_UI_SNAPSHOTS"] {
                try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
                try #require(rep.representation(using: .png, properties: [:]))
                    .write(to: URL(fileURLWithPath: directory).appendingPathComponent("extension-tabs-\(section).png"))
            }
        }
    }
}

private extension NSColor {
    var whiteComponentOrRed: CGFloat { (usingColorSpace(.deviceRGB) ?? self).redComponent }
}

@MainActor private final class TabStore: LibraryPersistence {
    var recoveryMessage: String? { nil }
    func load() throws -> LibraryDocument { LibraryDocument() }
    func save(_ document: LibraryDocument) throws {}
}
#endif
