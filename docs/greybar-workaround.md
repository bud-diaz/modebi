GNOMAD: Implement a Safe-Area-Aware, Vertically Constrained Desktop Viewport
The remote Ubuntu desktop must occupy the full available width of the iPhone screen, beginning immediately below the existing fixed gray overlay and ending above the iOS home indicator.
Target configuration for iPhone 14:
* Screen: 390 × 844 logical points.
* Viewer width: 390 points.
* Viewer X: 0.
* Viewer Y: approximately 65 points, dynamically determined by the bottom edge of the fixed gray overlay.
* Viewer height: approximately 745 points, calculated from the remaining available screen space.
* Target desktop aspect ratio: approximately 1:1.91.
* Suggested virtual Ubuntu resolution: 900 × 1719.
Implementation requirements:
1. Preserve the existing gray overlay and its position.
2. Position the desktop viewer directly beneath the overlay.
3. Resize the remote desktop framebuffer to match the viewer’s aspect ratio.
4. Ensure Ubuntu’s top panel, application windows, and dock are fully visible.
5. Extend the desktop to the bottom safe-area boundary.
6. Replace the fixed bottom controls toolbar with a single collapsible, draggable floating button.
7. Render the floating button above the remote desktop without affecting viewport dimensions.
8. Respect iOS safe-area insets and rounded screen corners.
9. Dynamically recalculate the viewport and remote resolution when orientation or device dimensions change.
10. Avoid cropping, stretching, or simply zooming the remote desktop.
Expected behavior: The desktop should behave like a native portrait-oriented display whose usable screen begins below GNOMAD’s fixed gray overlay.
One adjustment I’d make
I wouldn’t permanently hardcode 900 × 1719.
Instead, use this calculation:
const viewerWidth = screenWidth;
const viewerY = fixedOverlayBottom;
const viewerHeight =
  screenHeight - viewerY - bottomSafeArea;
const aspectRatio = viewerWidth / viewerHeight;
