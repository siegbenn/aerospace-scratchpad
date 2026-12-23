import AppKit

/// The icons of apps with a window you cannot see. Clicking one brings it back. On the
/// main thread only.
final class MenuBar: NSObject {
  // Like AeroSpace's workspace numbers.
  private static let size: CGFloat = 19.5
  private static let gap: CGFloat = 3.5
  /// How much of an app icon is a transparent margin, on each side.
  private static let margin: CGFloat = 25 / 256

  private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  private let clicked: (Window) -> Void
  private var windows: [Window] = []

  init(clicked: @escaping (Window) -> Void) {
    self.clicked = clicked
    super.init()
    item.autosaveName = "hidden-windows" // macOS remembers where you drag it
    // Always there, but empty. When it came and went, it once got no place in the bar.
    item.isVisible = true
    item.length = 0
    // Always the same, as menu bar managers recognize items by it.
    item.button?.setAccessibilityLabel("Hidden windows")
    item.button?.target = self
    item.button?.action = #selector(click)
  }

  func show(_ windows: [Window]) {
    if windows == self.windows { return }
    self.windows = windows
    item.length = windows.isEmpty ? 0 : NSStatusItem.variableLength
    item.button?.image = nil
    guard !windows.isEmpty else { return }

    let apps = windows.map { NSRunningApplication(processIdentifier: $0.app) }
    let (size, step) = (Self.size, Self.size + Self.gap)
    let width = CGFloat(windows.count) * step - Self.gap
    // The half point puts them level with the numbers.
    item.button?.image = NSImage(size: NSSize(width: width, height: size + 0.5), flipped: false) { _ in
      for (i, app) in apps.enumerated() {
        guard let icon = app?.icon else { continue }
        let margin = icon.size.width * Self.margin
        icon.draw(
          in: NSRect(x: CGFloat(i) * step, y: 0.5, width: size, height: size),
          from: NSRect(origin: .zero, size: icon.size).insetBy(dx: margin, dy: margin),
          operation: .sourceOver, fraction: 1)
      }
      return true
    }
    let names = apps.compactMap { $0?.localizedName }.joined(separator: ", ")
    item.button?.toolTip = "Hidden: \(names)"
  }

  @objc private func click() {
    guard let button = item.button, let image = button.image, let event = NSApp.currentEvent,
      !windows.isEmpty
    else { return }
    // The image is centered in the button.
    let x = button.convert(event.locationInWindow, from: nil).x
    let start = (button.bounds.width - image.size.width + Self.gap) / 2 - Self.gap
    let i = Int((x - start) / (Self.size + Self.gap))
    clicked(windows[min(max(i, 0), windows.count - 1)])
  }
}
