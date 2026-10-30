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

  private var font: Font { .system(size: fontSize, design: .monospaced) }

  private var cellSize: CGSize {
    let uiFont = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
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

      let foreground = attributes.inverse ? (attributes.background?.color ?? .black) : (attributes.foreground?.color ?? .primary)
      let background = attributes.inverse ? (attributes.foreground?.color ?? .white) : attributes.background?.color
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
  var color: Color {
    switch self {
    case .black: .black
    case .red: .red
    case .green: .green
    case .yellow: .yellow
    case .blue: .blue
    case .magenta: .purple
    case .cyan: .cyan
    case .white: .white
    }
  }
}
