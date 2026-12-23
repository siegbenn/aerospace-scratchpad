import AppKit

// Placing windows, which needs the Accessibility permission.

/// Sets the windows' frames and brings them to the front, the last one on top.
func place(_ placements: [Placement], above behind: [Window]) {
  let elements = placements.compactMap { item in
    element(of: item.window).map { (item, $0) }
  }
  for (item, element) in elements {
    var origin = item.frame.origin
    var size = item.frame.size
    let position = AXValueCreate(.cgPoint, &origin)!
    let dimensions = AXValueCreate(.cgSize, &size)!
    AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
    AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, dimensions)
  }
  raise(elements.map(\.1), placements.map(\.window), above: behind)
}

/// Brings windows to the front, the last one on top.
func raise(_ windows: [Window], above behind: [Window]) {
  raise(windows.compactMap(element), windows, above: behind)
}

private func raise(_ elements: [AXUIElement], _ windows: [Window], above behind: [Window]) {
  // An app that is just becoming active can still put its own window in front.
  for _ in 1...5 {
    for element in elements { AXUIElementPerformAction(element, kAXRaiseAction as CFString) }
    usleep(20_000)
    if areInFront(windows, of: behind) { return }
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

private func areInFront(_ windows: [Window], of behind: [Window]) -> Bool {
  let order = windowsOnScreen().map(\.native)
  let lowest = windows.compactMap { order.firstIndex(of: $0.native) }.max() ?? 0
  let highest = behind.compactMap { order.firstIndex(of: $0.native) }.min() ?? .max
  return lowest < highest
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
