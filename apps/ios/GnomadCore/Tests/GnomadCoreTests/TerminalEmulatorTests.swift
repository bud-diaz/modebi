import Foundation
import Testing
@testable import GnomadCore

struct TerminalEmulatorTests {
  private func rowText(_ screen: TerminalScreenBuffer, row: Int) -> String {
    String((0..<screen.columns).map { screen[row, $0].character })
  }

  @Test func plainTextAdvancesCursorAndWritesCharacters() {
    let emulator = TerminalEmulator(rows: 5, columns: 10)
    emulator.feed(Data("hi".utf8))

    #expect(rowText(emulator.screen, row: 0).hasPrefix("hi"))
    #expect(emulator.screen.cursorRow == 0)
    #expect(emulator.screen.cursorColumn == 2)
  }

  @Test func columnWraparoundMovesToNextRow() {
    let emulator = TerminalEmulator(rows: 5, columns: 4)
    emulator.feed(Data("abcd".utf8))

    #expect(rowText(emulator.screen, row: 0) == "abcd")
    #expect(emulator.screen.cursorRow == 1)
    #expect(emulator.screen.cursorColumn == 0)
  }

  @Test func carriageReturnAndLineFeedMoveTheCursor() {
    let emulator = TerminalEmulator(rows: 5, columns: 10)
    emulator.feed(Data("ab\r\ncd".utf8))

    #expect(rowText(emulator.screen, row: 0).hasPrefix("ab"))
    #expect(rowText(emulator.screen, row: 1).hasPrefix("cd"))
    #expect(emulator.screen.cursorRow == 1)
    #expect(emulator.screen.cursorColumn == 2)
  }

  @Test func writingPastTheLastRowScrollsUp() {
    let emulator = TerminalEmulator(rows: 2, columns: 10)
    emulator.feed(Data("first\r\nsecond\r\nthird".utf8))

    #expect(rowText(emulator.screen, row: 0).hasPrefix("second"))
    #expect(rowText(emulator.screen, row: 1).hasPrefix("third"))
  }

  @Test func cursorMovementSequencesAreClampedAtGridEdges() {
    let emulator = TerminalEmulator(rows: 5, columns: 10)
    emulator.feed(Data("\u{1B}[10A".utf8)) // up 10 from row 0 -- clamp to 0
    #expect(emulator.screen.cursorRow == 0)

    emulator.feed(Data("\u{1B}[3B\u{1B}[100C".utf8)) // down 3, then right past the edge
    #expect(emulator.screen.cursorRow == 3)
    #expect(emulator.screen.cursorColumn == 9)

    emulator.feed(Data("\u{1B}[100D".utf8)) // left past the edge
    #expect(emulator.screen.cursorColumn == 0)
  }

  @Test func absolutePositioningUsesOneBasedCoordinates() {
    let emulator = TerminalEmulator(rows: 5, columns: 10)
    emulator.feed(Data("\u{1B}[3;5H".utf8))

    #expect(emulator.screen.cursorRow == 2)
    #expect(emulator.screen.cursorColumn == 4)
  }

  @Test func eraseInLineModesClearTheExpectedRange() {
    let emulator = TerminalEmulator(rows: 3, columns: 10)
    emulator.feed(Data("abcdefghij".utf8))
    emulator.feed(Data("\u{1B}[1;5H".utf8))

    emulator.feed(Data("\u{1B}[0K".utf8)) // cursor (col 4) to end of line
    #expect(rowText(emulator.screen, row: 0) == "abcd      ")

    let emulator2 = TerminalEmulator(rows: 3, columns: 10)
    emulator2.feed(Data("abcdefghij".utf8))
    emulator2.feed(Data("\u{1B}[1;5H".utf8))
    emulator2.feed(Data("\u{1B}[1K".utf8)) // start of line to cursor (col 4) inclusive
    #expect(rowText(emulator2.screen, row: 0) == "     fghij")

    // Writing exactly `columns` characters wraps the cursor onto the next
    // row before this erase runs (`writeCharacter` wraps eagerly on fill,
    // unlike a real terminal's deferred-wrap-on-next-char behavior -- an
    // accepted simplification for this minimal emulator) -- reposition
    // explicitly first so the erase targets the row that's actually visible.
    let emulator3 = TerminalEmulator(rows: 3, columns: 10)
    emulator3.feed(Data("abcdefghij".utf8))
    emulator3.feed(Data("\u{1B}[1;1H".utf8))
    emulator3.feed(Data("\u{1B}[2K".utf8)) // whole line
    #expect(rowText(emulator3.screen, row: 0) == "          ")
  }

  @Test func eraseInDisplayModesClearTheExpectedRange() {
    // 5 columns, not 4, so writing a 4-character row doesn't trigger the
    // eager end-of-row wrap and shift the next row's write down by one.
    let emulator = TerminalEmulator(rows: 3, columns: 5)
    emulator.feed(Data("aaaa\r\nbbbb\r\ncccc".utf8))
    emulator.feed(Data("\u{1B}[2;1H".utf8)) // row 2 (index 1), col 1
    emulator.feed(Data("\u{1B}[0J".utf8)) // cursor to end of screen

    #expect(rowText(emulator.screen, row: 0) == "aaaa ")
    #expect(rowText(emulator.screen, row: 1) == "     ")
    #expect(rowText(emulator.screen, row: 2) == "     ")

    let emulator2 = TerminalEmulator(rows: 3, columns: 5)
    emulator2.feed(Data("aaaa\r\nbbbb\r\ncccc".utf8))
    emulator2.feed(Data("\u{1B}[2;1H".utf8))
    emulator2.feed(Data("\u{1B}[2J".utf8)) // whole screen
    for row in 0..<3 { #expect(rowText(emulator2.screen, row: row) == "     ") }
  }

  @Test func sgrColorAndBoldPersistUntilReset() {
    let emulator = TerminalEmulator(rows: 2, columns: 10)
    emulator.feed(Data("\u{1B}[1;31mred".utf8))

    for column in 0..<3 {
      let cell = emulator.screen[0, column]
      #expect(cell.attributes.bold)
      #expect(cell.attributes.foreground == .red)
    }

    emulator.feed(Data("\u{1B}[0mplain".utf8))
    let plainCell = emulator.screen[0, 3]
    #expect(!plainCell.attributes.bold)
    #expect(plainCell.attributes.foreground == nil)
  }

  @Test func decsetUnknownPrivateModesAreNoOpsAndNeverLeakIntoTheGrid() {
    let emulator = TerminalEmulator(rows: 2, columns: 10)
    emulator.feed(Data("\u{1B}[?9001h\u{1B}[?1004hhello".utf8))

    #expect(rowText(emulator.screen, row: 0).hasPrefix("hello"))
    #expect(emulator.screen.cursorVisible)
  }

  @Test func decsetCursorVisibilityToggles() {
    let emulator = TerminalEmulator(rows: 2, columns: 10)
    emulator.feed(Data("\u{1B}[?25l".utf8))
    #expect(!emulator.screen.cursorVisible)

    emulator.feed(Data("\u{1B}[?25h".utf8))
    #expect(emulator.screen.cursorVisible)
  }

  @Test func oscSequencesAreConsumedAndDiscardedRegardlessOfTerminator() {
    let emulator = TerminalEmulator(rows: 2, columns: 20)
    emulator.feed(Data("\u{1B}]0;window title\u{07}after-bel".utf8))
    #expect(rowText(emulator.screen, row: 0).hasPrefix("after-bel"))

    let emulator2 = TerminalEmulator(rows: 2, columns: 20)
    emulator2.feed(Data("\u{1B}]0;window title\u{1B}\\after-st".utf8))
    #expect(rowText(emulator2.screen, row: 0).hasPrefix("after-st"))
  }

  @Test func dsrReplyReportsTheActualTrackedCursorPosition() {
    let emulator = TerminalEmulator(rows: 5, columns: 10)
    emulator.feed(Data("\u{1B}[3;7H".utf8))

    let replies = emulator.feed(Data("\u{1B}[6n".utf8))

    #expect(replies == [Data("\u{1B}[3;7R".utf8)])
  }

  @Test func csiSequenceSplitAcrossFeedCallsStillParsesAsOne() {
    let emulator = TerminalEmulator(rows: 5, columns: 10)
    emulator.feed(Data("\u{1B}[3;7H".utf8).prefix(3)) // "\u{1B}[3"
    emulator.feed(Data("\u{1B}[3;7H".utf8).dropFirst(3)) // ";7H"

    #expect(emulator.screen.cursorRow == 2)
    #expect(emulator.screen.cursorColumn == 6)
  }

  @Test func multiByteUTF8CharacterSplitAcrossFeedCallsDecodesCorrectly() {
    let emulator = TerminalEmulator(rows: 2, columns: 10)
    let bytes = [UInt8]("é".utf8) // 2-byte UTF-8 sequence
    #expect(bytes.count == 2)

    emulator.feed(Data([bytes[0]]))
    emulator.feed(Data([bytes[1]]))

    #expect(emulator.screen[0, 0].character == "é")
    #expect(emulator.screen.cursorColumn == 1)
  }

  @Test func unknownCsiFinalBytesAreSwallowedWithoutCrashingOrLeaking() {
    let emulator = TerminalEmulator(rows: 2, columns: 10)
    emulator.feed(Data("\u{1B}[99zhello".utf8))

    #expect(rowText(emulator.screen, row: 0).hasPrefix("hello"))
  }

  @Test func resetClearsScreenAndParserState() {
    let emulator = TerminalEmulator(rows: 2, columns: 10)
    emulator.feed(Data("\u{1B}[1;31mhello".utf8))
    emulator.reset()

    #expect(rowText(emulator.screen, row: 0) == "          ")
    #expect(emulator.screen.cursorRow == 0)
    #expect(emulator.screen.cursorColumn == 0)
    #expect(emulator.screen[0, 0].attributes == .init())
  }
}
