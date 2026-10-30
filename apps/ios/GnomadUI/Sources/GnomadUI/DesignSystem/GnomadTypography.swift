import CoreText
import SwiftUI
import UIKit

/// Type roles for the GNOMAD design language (docs/gnomad-redesign-spec.md
/// section 3): Geist for interface type, IBM Plex Mono for hostnames and
/// technical/status labels.
///
/// Both families ship as OFL-licensed TTFs in `Resources/Fonts` and are
/// registered at launch by `GnomadFonts.registerIfNeeded()`. If registration
/// ever fails (missing resource bundle in a particular build path), every
/// role falls back to a system design with the same size/weight metrics --
/// `.default` for Geist, `.monospaced` for Plex Mono -- so the UI degrades
/// rather than breaks.
public enum GnomadTypography {
  // MARK: Spec roles (section 3 table)

  public static var display: Font { geist(34, weight: .heavy, relativeTo: .largeTitle) }
  public static var screenTitle: Font { geist(26, weight: .bold, relativeTo: .title) }
  public static var cardTitle: Font { geist(19, weight: .bold, relativeTo: .title3) }
  public static var body: Font { geist(15, weight: .regular, relativeTo: .body) }
  public static var bodyStrong: Font { geist(15, weight: .semibold, relativeTo: .body) }
  public static var caption: Font { geist(12, weight: .regular, relativeTo: .caption) }
  public static var button: Font { geist(15, weight: .bold, relativeTo: .body) }
  /// Uppercase section headings (`YOUR MACHINES`). Pair with `.tracking(eyebrowTracking)`.
  public static var eyebrow: Font { plexMono(12, weight: .semibold, relativeTo: .caption) }
  public static var technical: Font { plexMono(12, weight: .medium, relativeTo: .caption) }
  /// Connection progress labels. Pair with `.tracking(statusTracking)`.
  public static var status: Font { plexMono(11, weight: .semibold, relativeTo: .caption2) }

  public static let displayTracking: CGFloat = -0.7
  public static let screenTitleTracking: CGFloat = -0.4
  public static let cardTitleTracking: CGFloat = -0.2
  public static let eyebrowTracking: CGFloat = 1.1
  public static let technicalTracking: CGFloat = 0.1
  public static let statusTracking: CGFloat = 0.6

  // MARK: Families

  /// Interface type. Respects Dynamic Type via `relativeTo`.
  public static func geist(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
    GnomadFonts.registerIfNeeded()
    let name = geistPostScriptName(for: weight)
    guard GnomadFonts.isAvailable(name) else {
      return .system(size: size, weight: weight, design: .default)
    }
    return .custom(name, size: size, relativeTo: style)
  }

  /// Technical type: hostnames, connection details, status labels.
  public static func plexMono(_ size: CGFloat, weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .footnote) -> Font {
    GnomadFonts.registerIfNeeded()
    let name = plexMonoPostScriptName(for: weight)
    guard GnomadFonts.isAvailable(name) else {
      return .system(size: size, weight: weight, design: .monospaced)
    }
    return .custom(name, size: size, relativeTo: style)
  }

  /// UIKit counterpart for the few UIKit-hosted labels.
  public static func uiFont(geist size: CGFloat, weight: Font.Weight) -> UIFont {
    GnomadFonts.registerIfNeeded()
    return UIFont(name: geistPostScriptName(for: weight), size: size)
      ?? .systemFont(ofSize: size, weight: weight.uiFontWeight)
  }

  /// Non-Dynamic-Type-scaling Plex Mono, for the Terminal grid: its `Canvas`
  /// measures a fixed-size `UIFont` once to size the drawing surface, so the
  /// drawn `Font` must not silently scale independently of that measurement
  /// (see `uiFont(plexMono:weight:)`, used for the matching measurement).
  public static func plexMonoFixed(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
    GnomadFonts.registerIfNeeded()
    let name = plexMonoPostScriptName(for: weight)
    guard GnomadFonts.isAvailable(name) else {
      return .system(size: size, weight: weight, design: .monospaced)
    }
    return .custom(name, fixedSize: size)
  }

  /// UIKit counterpart to `plexMonoFixed`, for measuring fixed monospace
  /// cell metrics.
  public static func uiFont(plexMono size: CGFloat, weight: Font.Weight = .regular) -> UIFont {
    GnomadFonts.registerIfNeeded()
    return UIFont(name: plexMonoPostScriptName(for: weight), size: size)
      ?? .monospacedSystemFont(ofSize: size, weight: weight.uiFontWeight)
  }

  // The static Geist package has no ExtraBold (800) cut; `.heavy` (the
  // spec's 800 display/wordmark weight) uses Black, the nearest heavier cut.
  private static func geistPostScriptName(for weight: Font.Weight) -> String {
    switch weight {
    case .black, .heavy: "Geist-Black"
    case .bold: "Geist-Bold"
    case .semibold: "Geist-SemiBold"
    case .medium: "Geist-Medium"
    default: "Geist-Regular"
    }
  }

  private static func plexMonoPostScriptName(for weight: Font.Weight) -> String {
    switch weight {
    case .black, .heavy, .bold, .semibold: "IBMPlexMono-SmBld"
    case .medium: "IBMPlexMono-Medm"
    default: "IBMPlexMono"
    }
  }
}

/// Registers the bundled TTFs with CoreText once per process.
///
/// Deliberately avoids `Bundle.module`: its generated accessor `fatalError`s
/// when the resource bundle is absent, and the xtool and Xcode build paths
/// place SwiftPM resource bundles differently. Searching the app bundle
/// instead means a missing bundle only costs the fallback fonts, never a
/// launch crash.
public enum GnomadFonts {
  nonisolated(unsafe) private static var registrationDone = false
  nonisolated(unsafe) private static let lock = NSLock()

  public static func registerIfNeeded() {
    lock.lock()
    defer { lock.unlock() }
    guard !registrationDone else { return }
    registrationDone = true
    for url in fontURLs() {
      CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }
  }

  static func isAvailable(_ postScriptName: String) -> Bool {
    UIFont(name: postScriptName, size: 12) != nil
  }

  private static func fontURLs() -> [URL] {
    var bundles: [Bundle] = [Bundle.main]
    let fileManager = FileManager.default
    let roots = [Bundle.main.bundleURL, Bundle.main.resourceURL].compactMap { $0 }
    for root in roots {
      let children = (try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
      for child in children where child.lastPathComponent.contains("GnomadUI")
        && (child.pathExtension == "bundle" || child.pathExtension == "resources") {
        if let bundle = Bundle(url: child) { bundles.append(bundle) }
      }
    }
    var urls: [URL] = []
    for bundle in bundles {
      urls += bundle.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? []
      urls += bundle.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? []
    }
    var seen = Set<String>()
    return urls.filter { seen.insert($0.lastPathComponent).inserted }
  }
}

private extension Font.Weight {
  var uiFontWeight: UIFont.Weight {
    switch self {
    case .black: .black
    case .heavy: .heavy
    case .bold: .bold
    case .semibold: .semibold
    case .medium: .medium
    case .light: .light
    case .thin: .thin
    case .ultraLight: .ultraLight
    default: .regular
    }
  }
}
