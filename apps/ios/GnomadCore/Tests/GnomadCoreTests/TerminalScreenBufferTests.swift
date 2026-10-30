import Foundation
import Testing
@testable import GnomadCore

struct TerminalScreenBufferTests {
  private func rowText(_ row: [TerminalScreenBuffer.Cell]) -> String {
    String(row.map(\.character))
  }

  @Test func scrollingUpArchivesTheDiscardedTopRow() {
    var screen = TerminalScreenBuffer(rows: 2, columns: 5)
    screen.writeCharacter("a", attributes: .init())
    screen.setCursor(row: 1, column: 0)
    screen.scrollUpOneLine()

    #expect(screen.scrollback.count == 1)
    #expect(rowText(screen.scrollback[0]).hasPrefix("a"))
  }

  @Test func repeatedScrollsAppendOldestFirst() {
    var screen = TerminalScreenBuffer(rows: 2, columns: 5)
    screen.writeCharacter("a", attributes: .init())
    screen.scrollUpOneLine()
    screen.setCursor(row: 0, column: 0)
    screen.writeCharacter("b", attributes: .init())
    screen.scrollUpOneLine()

    #expect(screen.scrollback.count == 2)
    #expect(rowText(screen.scrollback[0]).hasPrefix("a"))
    #expect(rowText(screen.scrollback[1]).hasPrefix("b"))
  }

  @Test func scrollbackIsCappedAtCapacityDroppingOldest() {
    var screen = TerminalScreenBuffer(rows: 2, columns: 5)
    for _ in 0..<(TerminalScreenBuffer.scrollbackCapacity + 10) {
      screen.scrollUpOneLine()
    }
    #expect(screen.scrollback.count == TerminalScreenBuffer.scrollbackCapacity)
  }

  @Test func resetClearsScrollback() {
    var screen = TerminalScreenBuffer(rows: 2, columns: 5)
    screen.scrollUpOneLine()
    #expect(!screen.scrollback.isEmpty)
    screen.reset()
    #expect(screen.scrollback.isEmpty)
  }
}
