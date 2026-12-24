import AppKit

// Placing windows, which needs the Accessibility permission.

/// Puts windows in place and in front, the last one on top. Looks for them while
/// AeroSpace is still showing them, and then does both at once, as an app can be slow.
final class Arrangement {
  private let placements: [Placement]
  private let behind: [Window]
  private var elements: [AXUIElement?]
  private let lock = NSLock()
  private let work = DispatchGroup()

  init(_ placements: [Placement], above behind: [Window]) {
    self.placements = placements
    self.behind = behind
    elements = Array(repeating: nil, count: placements.count)
    for (i, item) in placements.enumerated() {
      DispatchQueue.global(qos: .userInteractive).async(group: work) {
        let found = element(of: item.window)
        self.lock.withLock { self.elements[i] = found }
      }
    }
  }

  /// Once AeroSpace has shown them.
  func finish() {
    work.wait()
    var found: [(window: Window, element: AXUIElement)] = []
    for (item, element) in zip(placements, elements) {
      guard let element else { continue }
      found.append((item.window, element))
      guard let frame = item.frame else { continue }
      DispatchQueue.global(qos: .userInteractive).async(group: work) { set(frame, of: element) }
    }
    raise(found, above: behind)
    work.wait()
  }
}

private func set(_ new: CGRect, of element: AXUIElement) {
  // AeroSpace mostly puts them back right, and an app may take long to resize.
  if frame(of: element) == new { return }
  var (origin, size) = (new.origin, new.size)
  let position = AXValueCreate(.cgPoint, &origin)!
  let dimensions = AXValueCreate(.cgSize, &size)!
  AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
  AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, dimensions)
}

/// From the app itself, which knows before macOS lists it.
func frame(of window: Window) -> CGRect? {
  element(of: window).flatMap(frame)
}

private func frame(of element: AXUIElement) -> CGRect? {
  var (position, dimensions): (CFTypeRef?, CFTypeRef?)
  AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position)
  AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &dimensions)
  var (origin, size) = (CGPoint.zero, CGSize.zero)
  guard let position, let dimensions,
    AXValueGetValue(position as! AXValue, .cgPoint, &origin),
    AXValueGetValue(dimensions as! AXValue, .cgSize, &size)
  else { return nil }
  return CGRect(origin: origin, size: size)
}

/// Brings windows to the front, the last one on top, which AeroSpace is selecting.
func raise(_ windows: [Window], above behind: [Window]) {
  raise(windows.compactMap { window in element(of: window).map { (window, $0) } }, above: behind)
}

private func raise(_ items: [(window: Window, element: AXUIElement)], above behind: [Window]) {
  guard let last = items.last?.window else { return }
  // macOS puts nothing above the active app. So this waits for the last window's app to
  // be active, which brings that window along, and then only raises the others. It looks
  // twice, because an app can still put another of its windows in front.
  let clock = ContinuousClock()
  let start = clock.now
  var rightSince: ContinuousClock.Instant?
  while clock.now - start < .milliseconds(150) {
    let order = windowsOnScreen().map(\.native)
    if areInFront(items.map(\.window), of: behind, in: order) {
      if let rightSince, clock.now - rightSince > .milliseconds(20) { return }
      rightSince = rightSince ?? clock.now
    } else {
      rightSince = nil
      let isLastInFront = areInFront([last], of: behind, in: order)
      if isLastInFront || clock.now - start > .milliseconds(60) {
        // Another window of the same app would cover it.
        let others = items.dropLast()
        let needsLast = !isLastInFront || others.contains { $0.window.app == last.app }
        for item in needsLast ? items[...] : others {
          AXUIElementPerformAction(item.element, kAXRaiseAction as CFString)
        }
      }
    }
    usleep(4_000)
  }
}

func isMinimized(_ window: Window) -> Bool {
  guard let element = element(of: window) else { return false }
  var value: CFTypeRef?
  AXUIElementCopyAttributeValue(element, kAXMinimizedAttribute as CFString, &value)
  return value as? Bool ?? false
}

func unminimize(_ window: Window) {
  guard let element = element(of: window) else { return }
  AXUIElementSetAttributeValue(element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
  AXUIElementPerformAction(element, kAXRaiseAction as CFString)
  NSRunningApplication(processIdentifier: window.app)?.activate()
}

/// The front one first.
func windowsOnScreen() -> [OnScreen] {
  let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
  return (list as? [[String: Any]] ?? []).compactMap {
    guard let native = $0[kCGWindowNumber as String] as? Int,
      let bounds = $0[kCGWindowBounds as String] as? NSDictionary,
      let frame = CGRect(dictionaryRepresentation: bounds)
    else { return nil }
    return OnScreen(native: native, frame: frame)
  }
}

/// All of them, and the last one on top.
private func areInFront(_ windows: [Window], of behind: [Window], in order: [Int]) -> Bool {
  let places = windows.compactMap { order.firstIndex(of: $0.native) }
  let highest = behind.compactMap { order.firstIndex(of: $0.native) }.min() ?? .max
  return places.count == windows.count && places == places.sorted(by: >)
    && places.first ?? 0 < highest
}

// The usual way to match a window's number to its accessibility element.
// AeroSpace relies on it too.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: inout CGWindowID) -> AXError

private func element(of window: Window) -> AXUIElement? {
  let app = AXUIElementCreateApplication(window.app)
  AXUIElementSetMessagingTimeout(app, 0.5) // a busy app must not hold up the rest
  var value: CFTypeRef?
  AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
  return (value as? [AXUIElement])?.first {
    var number: CGWindowID = 0
    return _AXUIElementGetWindow($0, &number) == .success && number == CGWindowID(window.native)
  }
}

/// The screen without the menu bar, from the top left like all window frames.
func screenArea() -> CGRect {
  guard let area = NSScreen.main?.visibleFrame, let main = NSScreen.screens.first else {
    return .zero
  }
  return CGRect(
    x: area.minX, y: main.frame.height - area.maxY, width: area.width, height: area.height)
}
