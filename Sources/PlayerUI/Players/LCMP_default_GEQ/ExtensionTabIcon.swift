import SwiftUI

/// The pictogram beside each extension tab title, so the tabs read without the language.
/// Drawn in the tab's foreground style; the title stays the accessibility name.
struct ExtensionTabIcon: View {
    let section: ExtensionSection
    /// Point size on macOS; iPhone adds 3pt like `Font.ui`.
    let size: CGFloat

    static func scaled(_ size: CGFloat) -> CGFloat {
        #if os(iOS)
        size + 3
        #else
        size
        #endif
    }

    var body: some View {
        let size = Self.scaled(self.size)
        Group {
            switch section {
            case .playlist: Image(systemName: "music.note.list").font(.system(size: size))
            case .source: MusicFolderIcon(size: size)
            case .visualization: ScreenMeterIcon(size: size)
            case .settings: Image(systemName: "gearshape").font(.system(size: size))
            }
        }.accessibilityHidden(true)
    }
}

/// 音源: a folder holding a music note (registered music files and folders).
struct MusicFolderIcon: View {
    let size: CGFloat
    var body: some View {
        ZStack {
            Image(systemName: "folder").font(.system(size: size))
            Image(systemName: "music.note").font(.system(size: size * 0.45, weight: .semibold)).offset(y: size * 0.08)
        }
    }
}

/// 表示: a screen frame holding the LED meter of the app icon. Unlit cells are drawn faintly.
struct ScreenMeterIcon: View {
    let size: CGFloat

    /// Lit cells per column, from the left.
    static let levels = [1, 3, 2, 4]
    static let segments = 4

    struct Cell: Equatable { let rect: CGRect; let lit: Bool }

    struct Layout {
        let frame: CGRect
        let lineWidth: CGFloat
        let cornerRadius: CGFloat
        let cells: [Cell]
    }

    /// Geometry for a canvas of `canvas` points whose height is the nominal icon size.
    static func layout(in canvas: CGSize) -> Layout {
        let size = canvas.height
        let line = max(1, size * 0.07)
        let frame = CGRect(origin: .zero, size: canvas).insetBy(dx: line / 2, dy: line / 2)
        let inner = frame.insetBy(dx: line / 2 + size * 0.14, dy: line / 2 + size * 0.14)
        let columns = CGFloat(levels.count), rows = CGFloat(segments)
        let columnGap = inner.width / columns * 0.28
        let columnWidth = (inner.width - columnGap * (columns - 1)) / columns
        let cellGap = inner.height / rows * 0.38
        let cellHeight = (inner.height - cellGap * (rows - 1)) / rows
        var cells: [Cell] = []
        for (column, level) in levels.enumerated() {
            for row in 0..<segments {
                let rect = CGRect(x: inner.minX + CGFloat(column) * (columnWidth + columnGap),
                                  y: inner.maxY - CGFloat(row + 1) * cellHeight - CGFloat(row) * cellGap,
                                  width: columnWidth, height: cellHeight)
                cells.append(Cell(rect: rect, lit: row < level))
            }
        }
        return Layout(frame: frame, lineWidth: line, cornerRadius: size * 0.16, cells: cells)
    }

    var body: some View {
        Canvas { context, canvas in
            let layout = Self.layout(in: canvas)
            context.stroke(Path(roundedRect: layout.frame, cornerRadius: layout.cornerRadius), with: .foreground, lineWidth: layout.lineWidth)
            for cell in layout.cells {
                let path = Path(roundedRect: cell.rect, cornerRadius: min(cell.rect.width, cell.rect.height) * 0.22)
                context.fill(path, with: cell.lit ? .foreground : .style(.foreground.opacity(0.25)))
            }
        }.frame(width: size * 1.3, height: size)
    }
}
