import Foundation

/// A fixed-size character grid with cursor state, mutated by `TerminalEmulator`
/// as it parses a raw PTY byte stream. Pure data + mutating operations -- no
/// parsing here, so it's trivially testable and reusable by any renderer.
public struct TerminalScreenBuffer: Equatable, Sendable {
  public enum TerminalColor: Sendable, Equatable {
    case black, red, green, yellow, blue, magenta, cyan, white
  }

  public struct Attributes: Sendable, Equatable {
    public var foreground: TerminalColor?
    public var background: TerminalColor?
    public var bold = false
    public var underline = false
    public var inverse = false

    public init(
      foreground: TerminalColor? = nil, background: TerminalColor? = nil,
      bold: Bool = false, underline: Bool = false, inverse: Bool = false
    ) {
      self.foreground = foreground
      self.background = background
      self.bold = bold
      self.underline = underline
      self.inverse = inverse
    }
  }

  public struct Cell: Sendable, Equatable {
    public var character: Character = " "
    public var attributes = Attributes()
  }

  public let rows: Int
  public let columns: Int
  /// Row-major, `rows * columns` cells -- flattened rather than `[[Cell]]`
  /// for simpler, single-allocation bounds math in the hot write path.
  public private(set) var cells: [Cell]
  public private(set) var cursorRow = 0
  public private(set) var cursorColumn = 0
  public var cursorVisible = true
  /// Inclusive scroll-region bounds, defaulting to the full screen. Only
  /// `scrollUpOneLine()` consults these; nothing currently narrows them
  /// (DECSTBM parsing is out of scope for the minimal bar this emulator
  /// targets -- see `TerminalEmulator`), but the field exists so a plain
  /// scroll is never confused with a region-aware one later.
  public var scrollRegionTop = 0
  public var scrollRegionBottom: Int
  /// Full rows pushed off the top of the grid by scrolling, oldest first --
  /// without this, output that scrolls past the fixed `rows`-tall live grid
  /// is gone for good, not just off-screen. Capped at `scrollbackCapacity`,
  /// FIFO.
  public private(set) var scrollback: [[Cell]] = []
  public static let scrollbackCapacity = 1000

  /// 24x80 matches the host's hardcoded `PtySize` (`host/gnomadd/src/terminal.rs`)
  /// -- there is no resize-negotiation message in the host protocol today.
  public init(rows: Int = 24, columns: Int = 80) {
    precondition(rows > 0 && columns > 0)
    self.rows = rows
    self.columns = columns
    self.cells = Array(repeating: Cell(), count: rows * columns)
    self.scrollRegionBottom = rows - 1
  }

  private func index(row: Int, column: Int) -> Int { row * columns + column }

  public subscript(row: Int, column: Int) -> Cell {
    cells[index(row: row, column: column)]
  }

  public mutating func reset() {
    cells = Array(repeating: Cell(), count: rows * columns)
    cursorRow = 0
    cursorColumn = 0
    cursorVisible = true
    scrollRegionTop = 0
    scrollRegionBottom = rows - 1
    scrollback = []
  }

  /// Writes one character at the cursor with the given attributes, then
  /// advances the cursor -- wrapping to the next line (with a scroll if
  /// already on the last row) when it runs past the last column.
  public mutating func writeCharacter(_ character: Character, attributes: Attributes) {
    cells[index(row: cursorRow, column: cursorColumn)] = Cell(character: character, attributes: attributes)
    cursorColumn += 1
    if cursorColumn >= columns {
      cursorColumn = 0
      advanceLine()
    }
  }

  public mutating func carriageReturn() {
    cursorColumn = 0
  }

  /// Moves to the next line, scrolling the scroll region up by one line if
  /// the cursor is already on its last row.
  public mutating func lineFeed() {
    advanceLine()
  }

  private mutating func advanceLine() {
    if cursorRow >= scrollRegionBottom {
      scrollUpOneLine()
    } else {
      cursorRow += 1
    }
  }

  public mutating func scrollUpOneLine() {
    // Only the primary scroll region's top row (the common case today --
    // DECSTBM region-narrowing isn't parsed, see the doc comment above)
    // feeds scrollback; a narrowed region's displaced row isn't leaving the
    // visible screen for good, so it shouldn't be archived as history.
    if scrollRegionTop == 0 {
      let discardedRow = (0..<columns).map { cells[index(row: 0, column: $0)] }
      scrollback.append(discardedRow)
      if scrollback.count > Self.scrollbackCapacity {
        scrollback.removeFirst(scrollback.count - Self.scrollbackCapacity)
      }
    }
    for row in scrollRegionTop..<scrollRegionBottom {
      for column in 0..<columns {
        cells[index(row: row, column: column)] = cells[index(row: row + 1, column: column)]
      }
    }
    for column in 0..<columns {
      cells[index(row: scrollRegionBottom, column: column)] = Cell()
    }
  }

  /// Absolute cursor positioning, clamped to the grid -- CSI `H`/`f` pass
  /// 1-based coordinates; callers convert before calling this.
  public mutating func setCursor(row: Int, column: Int) {
    cursorRow = min(max(row, 0), rows - 1)
    cursorColumn = min(max(column, 0), columns - 1)
  }

  public mutating func moveCursor(deltaRow: Int, deltaColumn: Int) {
    setCursor(row: cursorRow + deltaRow, column: cursorColumn + deltaColumn)
  }

  /// CSI `K` -- 0: cursor to end of line, 1: start of line to cursor, 2: whole line.
  public mutating func eraseInLine(mode: Int) {
    let (start, end): (Int, Int)
    switch mode {
    case 1: (start, end) = (0, cursorColumn)
    case 2: (start, end) = (0, columns - 1)
    default: (start, end) = (cursorColumn, columns - 1)
    }
    guard start <= end else { return }
    for column in start...end {
      cells[index(row: cursorRow, column: column)] = Cell()
    }
  }

  /// CSI `J` -- 0: cursor to end of screen, 1: start of screen to cursor, 2/3: whole screen.
  public mutating func eraseInDisplay(mode: Int) {
    switch mode {
    case 1:
      for row in 0..<cursorRow {
        for column in 0..<columns { cells[index(row: row, column: column)] = Cell() }
      }
      eraseInLine(mode: 1)
    case 2, 3:
      cells = Array(repeating: Cell(), count: rows * columns)
    default:
      eraseInLine(mode: 0)
      for row in (cursorRow + 1)..<rows {
        for column in 0..<columns { cells[index(row: row, column: column)] = Cell() }
      }
    }
  }
}
