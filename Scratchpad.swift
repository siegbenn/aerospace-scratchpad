import AppKit

// The scratchpad's windows wait on their own AeroSpace workspace. Showing it
// floats them over the current workspace. AeroSpace is in its `scratchpad` mode
// meanwhile, which its menu bar item shows as (S).
//
// `aerospace-scratchpad toggle` runs from the key binding, so it can resize
// windows with the permission AeroSpace already has. The background process has
// no permissions: it puts the windows away.

let scratchpadWorkspace = "S"
let taken = Notification.Name("aerospace-scratchpad.taken")
private let shown = Notification.Name("aerospace-scratchpad.shown")
private let hidden = Notification.Name("aerospace-scratchpad.hidden")

private func windows(on workspace: String) -> [Int] {
  aerospace("list-windows --workspace \(workspace) --format %{window-id}").compactMap { Int($0) }
}

// MARK: Key bindings

func toggleScratchpad() {
  let state = aerospace(
    "list-workspaces --focused",
    "list-windows --workspace \(scratchpadWorkspace) --format '%{window-id} %{window-id-native}'")
  // AeroSpace's number for a window, and macOS's. They differ in apps with tabs.
  let waiting = state.dropFirst().map { $0.split(separator: " ").compactMap { Int($0) } }
    .filter { $0.count == 2 }
  guard var workspace = state.first, let screen = NSScreen.main, !waiting.isEmpty else {
    return post(hidden)
  }
  // On the scratchpad's own workspace, show it over the previous one instead.
  if workspace == scratchpadWorkspace {
    workspace = aerospace("workspace-back-and-forth", "list-workspaces --focused").last ?? ""
    guard workspace != scratchpadWorkspace else { return }
  }

  let commands = waiting.flatMap {
    [
      "layout --window-id \($0[0]) floating",
      "move-node-to-workspace --window-id \($0[0]) \(workspace)",
    ]
  }
  let focus = "focus --window-id \(waiting[0][0])"
  aerospace((commands + [focus, "mode scratchpad"]).joined(separator: "; "))

  let area = screen.visibleFrame
  let frames = tiles(waiting.count, in: area.insetBy(dx: area.width * 0.08, dy: area.height * 0.08))
  // Last to first, so the focused one ends up in front.
  for (window, frame) in zip(waiting, frames).reversed() { raise(window[1], to: flipped(frame)) }

  let message = [workspace] + waiting.map { "\($0[0]) \($0[1])" }
  post(shown, message.joined(separator: "\n"))
}

/// Tells the background process.
func post(_ name: Notification.Name, _ message: String? = nil) {
  DistributedNotificationCenter.default().postNotificationName(
    name, object: message, deliverImmediately: true)
}

/// Splits the area like the tiled workspaces: each window halves what is left.
func tiles(_ count: Int, in area: CGRect, sideBySide: Bool = true) -> [CGRect] {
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

// The usual way to match a window's number to its accessibility element.
// AeroSpace relies on it too.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ id: inout CGWindowID) -> AXError

/// Converts between AppKit (from the bottom left) and window server (from the
/// top left) coordinates.
private func flipped(_ rect: CGRect) -> CGRect {
  let height = NSScreen.screens.first?.frame.height ?? 0
  return CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
}

/// The app that a window belongs to. Needs no permission.
private func owner(of window: Int) -> pid_t? {
  let list = CGWindowListCopyWindowInfo(.optionIncludingWindow, CGWindowID(window))
  return (list as? [[String: Any]])?.first?[kCGWindowOwnerPID as String] as? pid_t
}

/// Brings a window to the front and sets its frame. Without permission this does
/// nothing, and the window keeps its own size.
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

// MARK: Background process

final class Scratchpad {
  private var workspace = ""
  private var ids: [Int] = []
  private var others: Set<Int> = [] // windows that were already behind it
  private var pids: Set<pid_t> = []
  private var isOpen: Bool { !ids.isEmpty }

  init() {
    aerospace("mode main") // in case the last run ended with it open
    let center = DistributedNotificationCenter.default()
    center.addObserver(forName: shown, object: nil, queue: .main) { [weak self] in
      if let message = $0.object as? String { self?.show(message.components(separatedBy: "\n")) }
    }
    center.addObserver(forName: taken, object: nil, queue: .main) { [weak self] in
      if let message = $0.object as? String { self?.take(message.components(separatedBy: "\n")) }
    }
    center.addObserver(forName: hidden, object: nil, queue: .main) { [weak self] _ in
      self?.hide()
    }
  }

  private func show(_ message: [String]) {
    workspace = message[0]
    if !isOpen { pids = [] }
    let added = message.dropFirst().map { $0.split(separator: " ").compactMap { Int($0) } }
    // Showing again while open adds to what is there.
    ids += added.map { $0[0] }.filter { !ids.contains($0) }
    pids.formUnion(added.compactMap { owner(of: $0[1]) })
    others = Set(windows(on: workspace)).subtracting(ids)
  }

  /// Like Omarchy, leaving the scratchpad or the workspace puts it away.
  func focusChanged(to window: Int?, on workspace: String?) {
    guard isOpen else { return }
    if let workspace, workspace != self.workspace { return hide() }
    guard let window, !ids.contains(window) else { return }
    // A dialog or new window from one of the scratchpad's apps may stay.
    let isNew = !others.contains(window)
    if isNew, let pid = owner(of: window), pids.contains(pid) { return }
    hide()
  }

  private func hide() {
    guard isOpen else { return }
    aerospace((putAway() + ["mode main"]).joined(separator: "; "))
  }

  /// Makes the selected window an ordinary tiled one, here or on a workspace. The
  /// order matters: AeroSpace tiles a floating window beside the last one used, but
  /// not while that is another floating window.
  private func take(_ message: [String]) {
    guard isOpen,
      let window = aerospace("list-windows --focused --format %{window-id}").first.flatMap({ Int($0) })
    else { return }
    ids.removeAll { $0 == window }
    var commands = putAway()
    if message.count > 1 {
      commands.append("move-node-to-workspace --focus-follows-window \(message[1])")
    }
    commands += ["layout tiling", message[0], "mode main"]
    aerospace(commands.joined(separator: "; "))
  }

  /// The commands that send the windows back. Ones that were tiled or moved to
  /// another workspace in some other way stay there.
  private func putAway() -> [String] {
    let leaving = ids
    ids = []
    let floating = Set(
      aerospace("list-windows --workspace \(workspace) --format '%{window-id} %{window-layout}'")
        .filter { $0.hasSuffix(" floating") }.compactMap { Int($0.split(separator: " ")[0]) })
    return leaving.filter(floating.contains).map {
      "move-node-to-workspace --window-id \($0) \(scratchpadWorkspace)"
    }
  }
}
