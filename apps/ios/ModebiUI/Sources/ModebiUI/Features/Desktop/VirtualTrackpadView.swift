import SwiftUI

/// MVP virtual-trackpad surface shown in place of the direct-touch
/// placeholder when `InputMode.trackpad` is selected. The cursor dot
/// tracks the finger 1:1 while dragging and settles back to center with a
/// critically-damped spring on release -- real direct-manipulation feel
/// (apple-design skill: Response, Direct Manipulation, Behavior-over-
/// animation), but still visual-only. Forwarding pointer deltas into a
/// live RDP session needs a native FreeRDP input hook that doesn't exist
/// yet. Direct touch already gets a real pointer and right-click
/// (long-press) via `RDPSessionViewController`'s own gesture recognizers
/// once a session is connected -- do not wire this view's output anywhere
/// until an equivalent hook exists for trackpad-relative input.
struct VirtualTrackpadView: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var dotOffset: CGSize = .zero
  @State private var isDragging = false

  private let dotDiameter: CGFloat = 20

  var body: some View {
    GeometryReader { proxy in
      RoundedRectangle(cornerRadius: 20, style: .continuous)
        .fill(.white.opacity(0.08))
        .overlay(alignment: .center) {
          Circle()
            .fill(.white)
            .frame(width: dotDiameter, height: dotDiameter)
            .scaleEffect(isDragging ? 1.15 : 1)
            .shadow(radius: isDragging ? 6 : 2)
            .offset(dotOffset)
        }
        .overlay(alignment: .bottom) {
          Text(statusText)
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.7))
            .padding(.bottom, 10)
        }
        .contentShape(Rectangle())
        .gesture(
          DragGesture(minimumDistance: 0)
            .onChanged { value in
              isDragging = true
              dotOffset = clamped(value.translation, in: proxy.size)
            }
            .onEnded { _ in
              let settleAnimation: Animation = reduceMotion
                ? .easeOut(duration: 0.15)
                : .spring(response: 0.4, dampingFraction: 1.0)
              withAnimation(settleAnimation) {
                isDragging = false
                dotOffset = .zero
              }
            }
        )
    }
    .frame(minHeight: 160)
  }

  private func clamped(_ translation: CGSize, in size: CGSize) -> CGSize {
    let halfWidth = max(size.width / 2 - dotDiameter / 2, 0)
    let halfHeight = max(size.height / 2 - dotDiameter / 2, 0)
    return CGSize(
      width: min(max(translation.width, -halfWidth), halfWidth),
      height: min(max(translation.height, -halfHeight), halfHeight)
    )
  }

  private var statusText: String {
    isDragging ? "Not sent to the session yet" : "Drag to move the pointer"
  }
}
