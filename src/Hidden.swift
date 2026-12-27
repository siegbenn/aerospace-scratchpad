import CoreGraphics
import Foundation

// Which windows of this workspace you cannot see, for the menu bar. Like the rules, it
// only decides, so that tests/main.swift can check it.

/// A window as macOS shows it.
struct OnScreen: Equatable {
  let native: Int
  let frame: CGRect
}

struct HiddenWindows {
  /// A window counts as hidden if less of it than this can be seen.
  static let share: CGFloat = 0.25

  // By workspace. AeroSpace does not list minimized windows at all.
  private var listed: [Window: String] = [:]
  private var minimized: [Window: String] = [:]

  /// The covered and minimized windows and those of hidden apps, one per app, so that
  /// each app gets one icon. `screen` has the front window first. The open scratchpad's
  /// windows are left out: they cover the others only for a moment.
  mutating func find(
    _ now: Desktop, scratchpad: [Window], on screen: [OnScreen], isMinimized: (Window) -> Bool
  ) -> [Window] {
    let before = listed
    listed = Dictionary(uniqueKeysWithValues: now.windows.map { ($0.window, $0.workspace) })
    // A window that is gone was closed or minimized, or the screen is locked.
    minimized = minimized.merging(before) { $1 }
      .filter { listed[$0.key] == nil && isMinimized($0.key) }

    let here = now.windows.filter {
      $0.workspace == now.workspace && !scratchpad.contains($0.window)
    }
    let visible = here.filter { !$0.isHidden }.map(\.window)
    let hidden =
      here.filter(\.isInHiddenApp).map(\.window)
      + minimized.filter { $0.value == now.workspace }.keys
      + visible.filter { Self.visibleShare(of: $0, among: visible, on: screen, now.area) < Self.share }

    var apps: Set<Int32> = []
    return hidden.sorted { $0.id < $1.id }.filter { apps.insert($0.app).inserted }
  }

  /// The part of `screen` that AeroSpace manages. While this stays the same, no window
  /// was moved, resized, covered or minimized. Menus and the like do not count.
  static func managed(_ now: Desktop, on screen: [OnScreen]) -> [OnScreen] {
    let natives = Set(now.windows.map(\.window.native))
    return screen.filter { natives.contains($0.native) }
  }

  /// How long to wait before each look, until macOS has settled. Every look makes
  /// AeroSpace ask all apps about their windows, so they get further apart.
  static let waits: [TimeInterval] = [0.05, 0.05, 0.1, 0.2, 0.4]

  /// Whether macOS shows what AeroSpace reports. It takes a moment to catch up: the
  /// selected window comes to the front, and the others arrive on the screen.
  static func isSettled(_ now: Desktop, on screen: [OnScreen]) -> Bool {
    let here = now.windows.filter { $0.workspace == now.workspace && !$0.isHidden }.map(\.window)
    guard let selected = now.selected, here.contains(selected) else { return here.isEmpty }
    let natives = Set(here.map(\.native))
    let shown = screen.filter { natives.contains($0.native) }
    return shown.first?.native == selected.native && shown.count == here.count
      && shown.allSatisfy {
        // AeroSpace keeps other workspaces' windows in a corner, a pixel of them visible.
        let part = $0.frame.intersection(now.area)
        return part.width > 9 && part.height > 9
      }
  }

  private static func visibleShare(
    of window: Window, among others: [Window], on screen: [OnScreen], _ area: CGRect
  ) -> CGFloat {
    let natives = Set(others.map(\.native))
    let shown = screen.filter { natives.contains($0.native) }
    guard let i = shown.firstIndex(where: { $0.native == window.native }) else { return 0 }
    let frame = shown[i].frame
    var parts = [frame.intersection(area)]
    for above in shown[..<i] { parts = parts.flatMap { cut(above.frame, outOf: $0) } }
    let size = { (part: CGRect) in part.isNull ? 0 : part.width * part.height }
    return parts.map(size).reduce(0, +) / max(size(frame), 1)
  }

  /// What is left, as up to four parts: above, below, left and right.
  private static func cut(_ hole: CGRect, outOf part: CGRect) -> [CGRect] {
    let hole = hole.intersection(part)
    if hole.isEmpty { return [part] }
    return [
      CGRect(x: part.minX, y: part.minY, width: part.width, height: hole.minY - part.minY),
      CGRect(x: part.minX, y: hole.maxY, width: part.width, height: part.maxY - hole.maxY),
      CGRect(x: part.minX, y: hole.minY, width: hole.minX - part.minX, height: hole.height),
      CGRect(x: hole.maxX, y: hole.minY, width: part.maxX - hole.maxX, height: hole.height),
    ].filter { !$0.isEmpty }
  }
}
