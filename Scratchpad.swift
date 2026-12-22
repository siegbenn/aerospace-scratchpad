import AppKit

// The scratchpad's windows wait on a workspace of their own, which is never shown
// by itself. The scratchpad is either closed, or open over an ordinary workspace:
//
//   closed -> open    Super + S, or one of its windows is selected in any way
//                     (an app key, the Dock, Command + Tab)
//   open -> closed    Super + S, a window behind it or another workspace is
//                     selected, a window is taken out, or none are left
//
// While open, its windows float on the workspace below, and AeroSpace is in its
// `scratchpad` mode, which its menu bar item shows as (S).

let scratchpadWorkspace = "S"

/// AeroSpace's number for a window, and macOS's. They differ in apps with tabs.
private struct Window: Equatable {
  let id: Int
  let native: Int
}

/// What AeroSpace shows right now. Always asked for again, because events can
/// arrive after things have changed.
private struct Snapshot {
  var workspace = ""
  var selected: Window?
  var waiting: [Window] = [] // on the scratchpad's workspace

  init() {
    let format = "%{window-id} %{window-id-native}"
    let lines = aerospace(
      "list-workspaces --focused --format 'on %{workspace}'",
      "list-windows --focused --format 'selected \(format)'",
      "list-windows --workspace \(scratchpadWorkspace) --format 'waiting \(format)'")
    for line in lines {
      let words = line.split(separator: " ").map(String.init)
      if words.count == 2, words[0] == "on" { workspace = words[1] }
      guard words.count == 3, let id = Int(words[1]), let native = Int(words[2]) else { continue }
      if words[0] == "selected" { selected = Window(id: id, native: native) }
      if words[0] == "waiting" { waiting.append(Window(id: id, native: native)) }
    }
  }
}

final class Scratchpad {
  private enum State {
    case closed
    case open(windows: [Window], behind: Set<Int>)
  }

  private var state = State.closed
  // Ordinary workspaces only.
  private var workspace = "1"
  private var previousWorkspace: String?

  init() {
    let now = Snapshot().workspace
    if !now.isEmpty, now != scratchpadWorkspace { workspace = now }
    // The last run may have ended with the scratchpad open.
    if aerospace("list-modes --current").first == "scratchpad" {
      let left = UserDefaults.standard.array(forKey: "open") as? [Int] ?? []
      aerospace(sendBack(left) + ["mode main"])
    }
    update()
  }

  // MARK: Events

  /// Something was selected.
  func update() {
    let now = Snapshot()
    guard !now.workspace.isEmpty else { return }
    if now.workspace == scratchpadWorkspace {
      return now.waiting.isEmpty ? _ = aerospace("workspace \(workspace)") : open(now)
    }
    if now.workspace != workspace {
      close()
      previousWorkspace = workspace
      workspace = now.workspace
    } else if !belongs(now.selected) {
      close()
    }
    if now.selected == nil { deselect() }
  }

  /// On an empty workspace, macOS keeps the last app active although its window is
  /// hidden, and AeroSpace would not notice when that app is selected again. So
  /// this program, which has no windows, becomes the active one.
  private func deselect() {
    DispatchQueue.main.async {
      if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
    }
  }

  func toggle() {
    update()
    if case .open = state {
      close()
      return update()
    }
    let now = Snapshot()
    if !now.waiting.isEmpty { open(now) }
  }

  /// Makes the selected window an ordinary tiled one, here or on a workspace.
  func take(splitting split: String, to target: String?) {
    guard case .open(let windows, _) = state, let window = Snapshot().selected else { return }
    // The order matters: AeroSpace tiles a floating window beside the last one
    // used, but not while that is another floating window.
    var commands = sendBack(windows.map(\.id).filter { $0 != window.id })
    if let target { commands.append("move-node-to-workspace --focus-follows-window \(target)") }
    commands += ["layout tiling", split, "mode main"]
    state = .closed
    aerospace(commands)
    update()
  }

  func goBack() {
    if let previousWorkspace { aerospace("workspace \(previousWorkspace)") }
  }

  func goToNext() {
    let used = aerospace("list-workspaces --monitor focused --empty no")
      .filter { $0 != scratchpadWorkspace }
    let next = used.first { $0.localizedStandardCompare(workspace) == .orderedDescending }
    if let next = next ?? used.first { aerospace("workspace \(next)") }
  }

  // MARK: Changing state

  /// Opens over the current workspace. If already open, adds the waiting windows.
  private func open(_ now: Snapshot) {
    var windows: [Window] = []
    var behind = Set(
      aerospace("list-windows --workspace \(workspace) --format %{window-id}").compactMap { Int($0) })
    if case .open(let current, let currentBehind) = state {
      windows = current.filter { behind.contains($0.id) }
      behind = currentBehind
    }
    windows += now.waiting
    let selected = windows.first { $0 == now.selected } ?? now.waiting[0]
    windows = [selected] + windows.filter { $0 != selected }
    state = .open(windows: windows, behind: behind)
    UserDefaults.standard.set(windows.map(\.id), forKey: "open")

    aerospace(
      now.waiting.flatMap {
        [
          "layout --window-id \($0.id) floating",
          "move-node-to-workspace --window-id \($0.id) \(workspace)",
        ]
      } + ["focus --window-id \(selected.id)", "mode scratchpad"])
    requestArranging(windows.map(\.native))
  }

  private func close() {
    guard case .open(let windows, _) = state else { return }
    state = .closed
    aerospace(sendBack(windows.map(\.id)) + ["mode main"])
  }

  /// Whether the scratchpad stays open with this window selected. A dialog or new
  /// window from one of its apps may stay.
  private func belongs(_ window: Window?) -> Bool {
    guard case .open(let windows, let behind) = state else { return true }
    guard let window else { return false }
    if windows.contains(window) { return true }
    guard !behind.contains(window.id), let app = owner(of: window.native) else { return false }
    return windows.contains { owner(of: $0.native) == app }
  }

  /// Leaves windows that were tiled or moved elsewhere in some other way.
  private func sendBack(_ windows: [Int]) -> [String] {
    let lines = aerospace("list-windows --all --format '%{window-id} %{workspace} %{window-layout}'")
    return windows.filter { lines.contains("\($0) \(workspace) floating") }.map {
      "move-node-to-workspace --window-id \($0) \(scratchpadWorkspace)"
    }
  }
}
