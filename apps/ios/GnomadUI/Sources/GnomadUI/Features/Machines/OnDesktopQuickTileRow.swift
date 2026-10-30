import GnomadCore
import SwiftUI

/// "On Desktop"'s collapsed row: exactly the 3 `OnDesktopQuickTileRole`
/// tiles (Terminal, Files, "+"), in a user-chosen order. Long-press any tile
/// to enter a Home Screen-style wiggle/reorder mode; dragging past a
/// neighbor's midpoint swaps the two. Tapping "Done" persists the order via
/// `onReorder`.
struct OnDesktopQuickTileRow: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  var isCompanionPaired: Bool
  var order: [OnDesktopQuickTileRole]
  var onReorder: ([OnDesktopQuickTileRole]) -> Void
  var onSelectTerminal: () -> Void
  var onSelectFiles: () -> Void
  var onAddShortcut: () -> Void

  @State private var isReordering = false
  @State private var liveOrder: [OnDesktopQuickTileRole] = []
  @State private var draggedRole: OnDesktopQuickTileRole?
  @State private var dragTranslation: CGFloat = 0

  var body: some View {
    VStack(alignment: .trailing, spacing: GnomadSpacing.s2) {
      if isReordering {
        Button("Done") { endReordering() }
          .font(GnomadTypography.bodyStrong)
          .foregroundStyle(GnomadPalette.primary)
      }
      GeometryReader { geometry in
        let tileStep = (geometry.size.width + GnomadSpacing.s3) / 3
        HStack(spacing: GnomadSpacing.s3) {
          ForEach(currentOrder) { role in
            tile(for: role)
              .frame(maxWidth: .infinity)
              .offset(x: draggedRole == role ? dragTranslation : 0)
              .zIndex(draggedRole == role ? 1 : 0)
              .rotationEffect(.degrees(wiggleAngle(for: role)))
              .gesture(isReordering ? dragGesture(for: role, tileStep: tileStep) : nil)
              // `GnomadAppIcon` is itself a `Button`; a plain `.gesture()`
              // (what `.onLongPressGesture` uses under the hood) loses to
              // the Button's own built-in gesture recognizer and silently
              // never fires. `.simultaneousGesture` lets both the tap and
              // the long press recognize independently.
              .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                  withAnimation(GnomadMotion.standard) { beginReordering() }
                }
              )
          }
        }
      }
      .frame(height: 88)
    }
    .onAppear { liveOrder = order }
    .onChange(of: order) { _, newValue in
      guard !isReordering else { return }
      liveOrder = newValue
    }
  }

  private var currentOrder: [OnDesktopQuickTileRole] { liveOrder.isEmpty ? order : liveOrder }

  @ViewBuilder
  private func tile(for role: OnDesktopQuickTileRole) -> some View {
    switch role {
    case .terminal:
      GnomadAppIcon(title: "Terminal", systemImage: "terminal", isEnabled: isCompanionPaired && !isReordering, action: onSelectTerminal)
    case .files:
      GnomadAppIcon(title: "Files", systemImage: "folder", isEnabled: isCompanionPaired && !isReordering, action: onSelectFiles)
    case .addShortcut:
      GnomadAppIcon(title: "Shortcuts", systemImage: "plus", isEnabled: !isReordering, action: onAddShortcut)
    }
  }

  private func beginReordering() {
    liveOrder = order
    isReordering = true
    guard !reduceMotion else { return }
    withAnimation(.easeInOut(duration: 0.14).repeatForever(autoreverses: true)) {
      wigglePhase = 3
    }
  }

  private func endReordering() {
    wigglePhase = 0
    withAnimation(GnomadMotion.standard) { isReordering = false }
    onReorder(liveOrder)
  }

  /// A tiny, opposite-phase wiggle per tile -- gated behind Reduce Motion so
  /// reorder mode still works, just without the animated tilt.
  private func wiggleAngle(for role: OnDesktopQuickTileRole) -> Double {
    guard isReordering, !reduceMotion else { return 0 }
    let index = currentOrder.firstIndex(of: role) ?? 0
    return index.isMultiple(of: 2) ? wigglePhase : -wigglePhase
  }

  @State private var wigglePhase: Double = 0

  private func dragGesture(for role: OnDesktopQuickTileRole, tileStep: CGFloat) -> some Gesture {
    DragGesture()
      .onChanged { value in
        draggedRole = role
        dragTranslation = value.translation.width
        guard let index = liveOrder.firstIndex(of: role) else { return }
        if dragTranslation > tileStep / 2, index < liveOrder.count - 1 {
          liveOrder.swapAt(index, index + 1)
          dragTranslation -= tileStep
        } else if dragTranslation < -tileStep / 2, index > 0 {
          liveOrder.swapAt(index, index - 1)
          dragTranslation += tileStep
        }
      }
      .onEnded { _ in
        withAnimation(GnomadMotion.standard) {
          dragTranslation = 0
        }
        draggedRole = nil
      }
  }
}

#Preview("On Desktop quick tiles: default order") {
  OnDesktopQuickTileRow(
    isCompanionPaired: true,
    order: OnDesktopQuickTileOrderStore.defaultOrder,
    onReorder: { _ in },
    onSelectTerminal: {},
    onSelectFiles: {},
    onAddShortcut: {}
  )
  .padding()
  .background(GnomadPalette.backgroundGradient)
}
