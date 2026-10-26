import Foundation

/// Minimal VT/ANSI parser feeding a `TerminalScreenBuffer`. Deliberately not
/// full xterm/VT100 fidelity -- just enough that real PowerShell/OpenConsole
/// or bash sessions render correctly instead of leaking raw escape bytes as
/// garbage text (the bar `HANDOFF.md`/`docs/gnomad-verification-tracker.md`
/// describe for Terminal). Unrecognized sequences are swallowed, never
/// written into the grid.
///
/// `feed(_:)` is the only entry point; it mutates `screen` in place and
/// returns any reply bytes (currently only DSR cursor-position queries) the
/// caller must send back over the transport. State persists across calls, so
/// a sequence (or a multi-byte UTF-8 character) split across two WebSocket
/// frames parses correctly either way.
public final class TerminalEmulator {
  public private(set) var screen: TerminalScreenBuffer

  private enum State { case ground, escape, csiParam, oscString }
  private var state: State = .ground
  private var csiPrivate = false
  private var csiIsFirstByte = false
  private var csiParams: [Int] = []
  private var oscSawEscape = false
  /// Bytes held back because they're the start of a multi-byte UTF-8
  /// character that hadn't fully arrived yet -- prepended to the next
  /// `feed()` call's data. Ground-state-only; escape/CSI/OSC carry over via
  /// `state` itself instead, since byte-at-a-time control parsing never
  /// needs to know a sequence's total length in advance.
  private var pendingUTF8: [UInt8] = []

  private var attributes = TerminalScreenBuffer.Attributes()

  public init(rows: Int = 24, columns: Int = 80) {
    screen = TerminalScreenBuffer(rows: rows, columns: columns)
  }

  public func reset() {
    screen.reset()
    state = .ground
    csiPrivate = false
    csiIsFirstByte = false
    csiParams = []
    oscSawEscape = false
    pendingUTF8 = []
    attributes = .init()
  }

  @discardableResult
  public func feed(_ data: Data) -> [Data] {
    var bytes = pendingUTF8
    bytes.append(contentsOf: data)
    pendingUTF8 = []

    var replies: [Data] = []
    var index = 0
    while index < bytes.count {
      let byte = bytes[index]
      switch state {
      case .ground:
        if byte == 0x1B {
          state = .escape
          index += 1
        } else if byte < 0x20 || byte == 0x7F {
          handleControlCharacter(byte)
          index += 1
        } else {
          let length = Self.utf8SequenceLength(leadingByte: byte)
          if index + length > bytes.count {
            pendingUTF8 = Array(bytes[index...])
            index = bytes.count
            break
          }
          let characterBytes = Array(bytes[index..<(index + length)])
          if let decoded = String(bytes: characterBytes, encoding: .utf8), let character = decoded.first {
            screen.writeCharacter(character, attributes: attributes)
          }
          index += length
        }

      case .escape:
        switch byte {
        case UInt8(ascii: "["):
          state = .csiParam
          csiPrivate = false
          csiIsFirstByte = true
          csiParams = [0]
        case UInt8(ascii: "]"):
          state = .oscString
          oscSawEscape = false
        default:
          state = .ground
        }
        index += 1

      case .csiParam:
        if csiIsFirstByte {
          csiIsFirstByte = false
          if byte == UInt8(ascii: "?") {
            csiPrivate = true
            index += 1
            break
          }
        }
        if byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") {
          csiParams[csiParams.count - 1] = csiParams[csiParams.count - 1] * 10 + Int(byte - UInt8(ascii: "0"))
        } else if byte == UInt8(ascii: ";") {
          csiParams.append(0)
        } else if byte >= 0x40 && byte <= 0x7E {
          handleCSI(finalByte: byte, params: csiParams, isPrivate: csiPrivate, replies: &replies)
          state = .ground
        }
        index += 1

      case .oscString:
        if oscSawEscape {
          oscSawEscape = false
          state = .ground
        } else if byte == 0x07 {
          state = .ground
        } else if byte == 0x1B {
          oscSawEscape = true
        }
        index += 1
      }
    }
    return replies
  }

  private func handleControlCharacter(_ byte: UInt8) {
    switch byte {
    case 0x0D: screen.carriageReturn()
    case 0x0A: screen.lineFeed()
    case 0x08: screen.moveCursor(deltaRow: 0, deltaColumn: -1)
    case 0x09:
      let next = min(((screen.cursorColumn / 8) + 1) * 8, screen.columns - 1)
      screen.moveCursor(deltaRow: 0, deltaColumn: next - screen.cursorColumn)
    default:
      break
    }
  }

  private func handleCSI(finalByte: UInt8, params: [Int], isPrivate: Bool, replies: inout [Data]) {
    if isPrivate {
      // DECSET/DECRST. Only cursor visibility (?25) is modeled -- everything
      // else, notably ConPTY's win32-input-mode (?9001) and focus-reporting
      // (?1004) called out in HANDOFF.md, is a deliberate no-op: recognized
      // and consumed, never leaked into the grid, never crashes.
      if params.first == 25 {
        screen.cursorVisible = (finalByte == UInt8(ascii: "h"))
      }
      return
    }

    func param(_ index: Int, default defaultValue: Int) -> Int {
      guard index < params.count, params[index] != 0 else { return defaultValue }
      return params[index]
    }

    switch finalByte {
    case UInt8(ascii: "A"): screen.moveCursor(deltaRow: -param(0, default: 1), deltaColumn: 0)
    case UInt8(ascii: "B"): screen.moveCursor(deltaRow: param(0, default: 1), deltaColumn: 0)
    case UInt8(ascii: "C"): screen.moveCursor(deltaRow: 0, deltaColumn: param(0, default: 1))
    case UInt8(ascii: "D"): screen.moveCursor(deltaRow: 0, deltaColumn: -param(0, default: 1))
    case UInt8(ascii: "H"), UInt8(ascii: "f"):
      screen.setCursor(row: param(0, default: 1) - 1, column: param(1, default: 1) - 1)
    case UInt8(ascii: "K"):
      screen.eraseInLine(mode: params.first ?? 0)
    case UInt8(ascii: "J"):
      screen.eraseInDisplay(mode: params.first ?? 0)
    case UInt8(ascii: "m"):
      applySGR(params)
    case UInt8(ascii: "n"):
      if params.first == 6 {
        let reply = "\u{1B}[\(screen.cursorRow + 1);\(screen.cursorColumn + 1)R"
        replies.append(Data(reply.utf8))
      }
    default:
      break
    }
  }

  private func applySGR(_ params: [Int]) {
    if params.isEmpty || params == [0] {
      attributes = .init()
      return
    }
    for code in params {
      switch code {
      case 0: attributes = .init()
      case 1: attributes.bold = true
      case 4: attributes.underline = true
      case 7: attributes.inverse = true
      case 22: attributes.bold = false
      case 24: attributes.underline = false
      case 27: attributes.inverse = false
      case 30...37: attributes.foreground = Self.ansiColor(for: code - 30)
      case 39: attributes.foreground = nil
      case 40...47: attributes.background = Self.ansiColor(for: code - 40)
      case 49: attributes.background = nil
      default: break
      }
    }
  }

  private static func ansiColor(for index: Int) -> TerminalScreenBuffer.TerminalColor {
    switch index {
    case 0: .black
    case 1: .red
    case 2: .green
    case 3: .yellow
    case 4: .blue
    case 5: .magenta
    case 6: .cyan
    default: .white
    }
  }

  private static func utf8SequenceLength(leadingByte: UInt8) -> Int {
    if leadingByte & 0b1000_0000 == 0 { return 1 }
    if leadingByte & 0b1110_0000 == 0b1100_0000 { return 2 }
    if leadingByte & 0b1111_0000 == 0b1110_0000 { return 3 }
    if leadingByte & 0b1111_1000 == 0b1111_0000 { return 4 }
    return 1
  }
}
