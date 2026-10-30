import GnomadCore
import SwiftUI
import UIKit

/// Draws a `TerminalScreenBuffer` as a fixed-size monospaced grid via
/// `Canvas`, one draw call per contiguous same-attribute run per row (not
/// per cell -- a 24x80 grid is ~24-ish draws in the common case, not ~1920).
/// 80 monospaced columns don't fit an iPhone's width at a readable size, so
/// this view reports its full natural size and expects to be hosted inside
/// a `ScrollView([.horizontal, .vertical])` -- pan, not zoom, for this
/// minimal pass.
struct TerminalScreenView: View {
  let screen: TerminalScreenBuffer

  private let fontSize: CGFloat = 14

  private var font: Font { GnomadTypography.plexMonoFixed(fontSize, weight: .regular) }

  private var cellSize: CGSize {
    let uiFont = GnomadTypography.uiFont(plexMono: fontSize, weight: .regular)
    let width = ("0" as NSString).size(withAttributes: [.font: uiFont]).width
    return CGSize(width: width, height: uiFont.lineHeight)
  }

  var body: some View {
    let size = cellSize
    Canvas { context, _ in
      for row in 0..<screen.rows {
        drawRow(row, cellSize: size, in: &context)
      }
      drawCursor(cellSize: size, in: &context)
    }
    .frame(width: size.width * CGFloat(screen.columns), height: size.height * CGFloat(screen.rows))
  }

  private func drawRow(_ row: Int, cellSize: CGSize, in context: inout GraphicsContext) {
    var column = 0
    while column < screen.columns {
      let attributes = screen[row, column].attributes
      var runEnd = column
      while runEnd + 1 < screen.columns, screen[row, runEnd + 1].attributes == attributes {
        runEnd += 1
      }

      let text = String((column...runEnd).map { screen[row, $0].character })
      let origin = CGPoint(x: CGFloat(column) * cellSize.width, y: CGFloat(row) * cellSize.height)
      let runWidth = cellSize.width * CGFloat(runEnd - column + 1)

      let foreground = attributes.inverse ? (attributes.background?.color ?? GnomadPalette.black) : (attributes.foreground?.color ?? GnomadPalette.terminalForeground)
      let background = attributes.inverse ? (attributes.foreground?.color ?? GnomadPalette.terminalForeground) : attributes.background?.color
      if let background {
        context.fill(Path(CGRect(origin: origin, size: CGSize(width: runWidth, height: cellSize.height))), with: .color(background))
      }

      var run = Text(text).font(font).foregroundColor(foreground)
      if attributes.bold { run = run.bold() }
      if attributes.underline { run = run.underline() }
      context.draw(run, at: CGPoint(x: origin.x, y: origin.y + cellSize.height / 2), anchor: .leading)

      column = runEnd + 1
    }
  }

  private func drawCursor(cellSize: CGSize, in context: inout GraphicsContext) {
    guard screen.cursorVisible else { return }
    let rect = CGRect(
      x: CGFloat(screen.cursorColumn) * cellSize.width,
      y: CGFloat(screen.cursorRow) * cellSize.height,
      width: cellSize.width,
      height: cellSize.height
    )
    context.fill(Path(rect), with: .color(.gray.opacity(0.4)))
  }
}

private extension TerminalScreenBuffer.TerminalColor {
  /// Maps the 8 ANSI colors onto the app's themed palette rather than
  /// literal SwiftUI colors, so the Terminal grid repaints with the active
  /// theme like every other screen. The design system only has 6 distinct
  /// hue-bearing tokens for 8 ANSI colors, so cyan/primary and
  /// magenta/secondary are a deliberate, bounded reuse.
  var color: Color {
    switch self {
    case .black: GnomadPalette.black
    case .red: GnomadPalette.danger
    case .green: GnomadPalette.success
    case .yellow: GnomadThemeStore.shared.current.warning
    case .blue: GnomadThemeStore.shared.current.info
    case .magenta: GnomadPalette.secondary
    case .cyan: GnomadPalette.primary
    case .white: GnomadPalette.text
    }
  }
}
