import AppKit

/// Fills most of the screen with the windows, split like the tiled workspaces.
func arrange(_ windows: [Window]) {
  guard let area = NSScreen.main?.visibleFrame else { return }
  let frames = tiles(windows.count, in: area.insetBy(dx: area.width * 0.08, dy: area.height * 0.08))
  // Last to first, so the selected one ends up in front.
  for (window, frame) in zip(windows, frames).reversed() { raise(window, to: flipped(frame)) }
}

/// Each window halves what is left.
private func tiles(_ count: Int, in area: CGRect, sideBySide: Bool = true) -> [CGRect] {
  guard count > 1 else { return [area] }
  let gap: CGFloat = 8
  var first = area
  var rest = area
  if sideBySide {
    first.size.width = (area.width - gap) / 2
    rest.size.width = first.width
    rest.origin.x = first.maxX + gap
  } else {
    first.size.height = (area.height - gap) / 2
    rest.size.height = first.height
    first.origin.y = rest.maxY + gap
  }
  return [first] + tiles(count - 1, in: rest, sideBySide: !sideBySide)
}

/// Converts from AppKit (from the bottom left) to window server (from the top
/// left) coordinates.
private func flipped(_ rect: CGRect) -> CGRect {
  let height = NSScreen.screens.first?.frame.height ?? 0
  return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
}

// The usual way to match a window's number to its accessibility element.
// AeroSpace relies on it too.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: inout CGWindowID) -> AXError

/// Brings a window to the front and sets its frame.
private func raise(_ window: Window, to frame: CGRect) {
  let app = AXUIElementCreateApplication(window.app)
  AXUIElementSetMessagingTimeout(app, 0.5) // a busy app must not hold up the rest
  var value: CFTypeRef?
  AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value)
  let element = (value as? [AXUIElement])?.first {
    var number: CGWindowID = 0
    return _AXUIElementGetWindow($0, &number) == .success && number == CGWindowID(window.native)
  }
  guard let element else { return }
  var origin = frame.origin
  var size = frame.size
  let position = AXValueCreate(.cgPoint, &origin)!
  let dimensions = AXValueCreate(.cgSize, &size)!
  AXUIElementPerformAction(element, kAXRaiseAction as CFString)
  AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, position)
  AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, dimensions)
}
