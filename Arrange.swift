import AppKit

// Sizes the open scratchpad's windows. That needs the Accessibility permission,
// which AeroSpace has and passes on to what it starts. So the background process
// leaves the numbers in a file and has AeroSpace run `aerospace-scratchpad arrange`.

private let arrangement = NSTemporaryDirectory() + "aerospace-scratchpad"

/// Takes macOS's window numbers, the selected one first.
func requestArranging(_ windows: [Int]) {
  let text = windows.map(String.init).joined(separator: "\n")
  try? text.write(toFile: arrangement, atomically: true, encoding: .utf8)
  runAerospace(["trigger-binding", "--mode", "arrange", "a"])
}

/// Fills most of the screen, split like the tiled workspaces.
func arrange() {
  guard let text = try? String(contentsOfFile: arrangement, encoding: .utf8),
    let area = NSScreen.main?.visibleFrame
  else { return }
  let windows = text.split(separator: "\n").compactMap { Int($0) }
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

/// The app that a window belongs to. Needs no permission.
func owner(of window: Int) -> pid_t? {
  let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window))
  return (list as? [[String: Any]])?.first?[kCGWindowOwnerPID as String] as? pid_t
}

// The usual way to match a window's number to its accessibility element.
// AeroSpace relies on it too.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: inout CGWindowID) -> AXError

/// Brings a window to the front and sets its frame.
private func raise(_ id: Int, to frame: CGRect) {
  guard let pid = owner(of: id) else { return }
  var value: CFTypeRef?
  AXUIElementCopyAttributeValue(
    AXUIElementCreateApplication(pid), kAXWindowsAttribute as CFString, &value)
  let window = (value as? [AXUIElement])?.first {
    var number: CGWindowID = 0
    return _AXUIElementGetWindow($0, &number) == .success && number == CGWindowID(id)
  }
  guard let window else { return }
  var origin = frame.origin
  var size = frame.size
  let position = AXValueCreate(.cgPoint, &origin)!
  let dimensions = AXValueCreate(.cgSize, &size)!
  // Size again at the end: macOS limits it while the window is near an edge.
  AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
  AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, position)
  AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
  AXUIElementPerformAction(window, kAXRaiseAction as CFString)
}
