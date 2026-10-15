import SwiftUI

/// MVP virtual-trackpad surface shown in place of the direct-touch
/// placeholder when `InputMode.trackpad` is selected. Visual drag feedback
/// only: forwarding pointer deltas into a live RDP session needs a native
/// FreeRDP input hook that doesn't exist yet. Direct touch already gets a
/// real pointer and right-click (long-press) via `RDPSessionViewController`
/// 's own gesture recognizers once a session is connected -- do not present
/// this view as functional pointer control until an equivalent hook exists
/// for trackpad-relative input.
struct VirtualTrackpadView: View {
  @GestureState private var dragTranslation: CGSize = .zero
  @State private var lastDragTranslation: CGSize = .zero

  var body: some View {
    RoundedRectangle(cornerRadius: 20, style: .continuous)
      .fill(.white.opacity(0.08))
      .overlay(
        VStack(spacing: 8) {
          Image(systemName: "rectangle.and.hand.point.up.left")
            .font(.title2)
          Text(statusText)
            .font(.caption)
            .multilineTextAlignment(.center)
        }
        .foregroundStyle(.white.opacity(0.85))
        .padding()
      )
      .frame(minHeight: 160)
      .gesture(
        DragGesture(minimumDistance: 0)
          .updating($dragTranslation) { value, state, _ in state = value.translation }
          .onEnded { value in lastDragTranslation = value.translation }
      )
  }

  private var statusText: String {
    let translation = dragTranslation == .zero ? lastDragTranslation : dragTranslation
    guard translation != .zero else {
      return "Drag to move the pointer. Not sent to the session yet."
    }
    return String(format: "dx: %.0f  dy: %.0f (visual only)", translation.width, translation.height)
  }
}
