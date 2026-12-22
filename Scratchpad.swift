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
// `scratchpad` mode, which its menu bar item shows as (S). Super + S only switches
// the mode, and this follows.

let scratchpadWorkspace = "S"

struct Window: Equatable {
  let id: Int
  let native: Int // macOS's number, which differs in apps with tabs
  let app: pid_t
}

final class Scratchpad {
  private enum State {
    case closed
    case open(windows: [Window], behind: Set<Int>)
  }

  private let aerospace: AeroSpace
  private var state = State.closed
  private var last: Snapshot
  private var waiting: [Window] { last.windows(on: scratchpadWorkspace) }
  // Ordinary workspaces only.
  private var workspace = "1"
  private var previousWorkspace: String?

  init(_ aerospace: AeroSpace) {
    self.aerospace = aerospace
    last = Snapshot(aerospace)
    if last.workspace != scratchpadWorkspace { workspace = last.workspace }
    // The last run may have ended with the scratchpad open.
    if last.mode == "scratchpad" {
      let left = UserDefaults.standard.array(forKey: "open") as? [Int] ?? []
      aerospace.run(sendBack(left) + ["mode main"])
    }
    update()
  }

  // MARK: Events

  /// An app's key was pressed. Opening the scratchpad before the app becomes active
  /// keeps AeroSpace from showing the scratchpad's workspace first.
  func select(app name: String) {
    guard let path = NSWorkspace.shared.fullPath(forApplication: name) else { return }
    let url = URL(fileURLWithPath: path).standardizedFileURL
    let running = NSWorkspace.shared.runningApplications.first {
      $0.bundleURL?.standardizedFileURL == url
    }
    if let app = running?.processIdentifier {
      look()
      let elsewhere = last.windows(of: app).contains { !waiting.contains($0) }
      if !elsewhere, let window = waiting.first(where: { $0.app == app }) {
        return open(selecting: window)
      }
      // The same for closing it: do not wait for the app.
      if case .open(let windows, _) = state, !windows.contains(where: { $0.app == app }) { close() }
    }
    NSWorkspace.shared.openApplication(at: url, configuration: .init())
  }

  /// An app became active in another way. When it is one of the scratchpad's,
  /// AeroSpace is about to show the scratchpad's workspace and then hide this one.
  /// A command stops that if it comes in between, so this does not look first.
  func activated(_ app: pid_t) {
    guard waiting.contains(where: { $0.app == app }) else { return }
    let selected = aerospace.run(
      "test %{workspace} = \(scratchpadWorkspace) && layout floating"
        + " && move-node-to-workspace --focus-follows-window \(workspace)"
        + " && list-windows --focused --format %{window-id}")
    if let id = selected.first.flatMap({ Int($0) }), let window = waiting.first(where: { $0.id == id }) {
      open(selecting: window)
    }
  }

  /// Something was selected, or Super + S switched the mode.
  func update() {
    look()
    if last.workspace == scratchpadWorkspace {
      guard let window = last.selected ?? waiting.first else {
        aerospace.run("workspace \(workspace)")
        return
      }
      return open(selecting: window)
    }
    if last.workspace != workspace {
      close()
      previousWorkspace = workspace
      workspace = last.workspace
    } else if case .closed = state, last.mode == "scratchpad" {
      if let window = waiting.first { open(selecting: window) } else { aerospace.run("mode main") }
    } else if last.mode == "main" || !belongs(last.selected) {
      close()
    }
    if last.selected == nil { deselect() }
  }

  /// Makes the selected window an ordinary tiled one, here or on a workspace.
  func take(splitting split: String, to target: String?) {
    look()
    guard case .open(let windows, _) = state, let window = last.selected else { return }
    // The order matters: AeroSpace tiles a floating window beside the last one
    // used, but not while that is another floating window.
    var commands = sendBack(windows.map(\.id).filter { $0 != window.id })
    if let target { commands.append("move-node-to-workspace --focus-follows-window \(target)") }
    commands += ["layout tiling", split, "mode main"]
    state = .closed
    aerospace.run(commands)
    update()
  }

  func goBack() {
    if let previousWorkspace { aerospace.run("workspace \(previousWorkspace)") }
  }

  func goToNext() {
    let used = aerospace.run("list-workspaces --monitor focused --empty no")
      .filter { $0 != scratchpadWorkspace }
    let next = used.first { $0.localizedStandardCompare(workspace) == .orderedDescending }
    if let next = next ?? used.first { aerospace.run("workspace \(next)") }
  }

  // MARK: Changing state

  private func look() { last = Snapshot(aerospace) }

  /// Opens over the current workspace. If already open, adds the waiting windows.
  private func open(selecting selected: Window) {
    let here = last.windows(on: workspace)
    var windows = waiting
    var behind = Set(here.map(\.id))
    if case .open(let current, let currentBehind) = state {
      windows = current.filter(here.contains) + windows
      behind = currentBehind
    }
    windows = [selected] + windows.filter { $0 != selected }
    state = .open(windows: windows, behind: behind)

    aerospace.run(
      bringOver(waiting) + ["focus --window-id \(selected.id)"] + switchMode(to: "scratchpad"))
    arrange(windows)
    UserDefaults.standard.set(windows.map(\.id), forKey: "open")
    look()
  }

  private func close() {
    guard case .open(let windows, _) = state else { return }
    state = .closed
    aerospace.run(sendBack(windows.map(\.id)) + switchMode(to: "main"))
    look()
  }

  /// Leaves it alone if Super + S already did, so a quick second press counts.
  private func switchMode(to mode: String) -> [String] { last.mode == mode ? [] : ["mode \(mode)"] }

  private func bringOver(_ windows: [Window]) -> [String] {
    windows.flatMap {
      [
        "layout --window-id \($0.id) floating",
        "move-node-to-workspace --window-id \($0.id) \(workspace)",
      ]
    }
  }

  /// Leaves windows that were tiled or moved elsewhere in some other way.
  private func sendBack(_ windows: [Int]) -> [String] {
    windows.filter { last.isFloating($0, on: workspace) }.map {
      "move-node-to-workspace --window-id \($0) \(scratchpadWorkspace)"
    }
  }

  /// Whether the scratchpad stays open with this window selected. A dialog or new
  /// window from one of its apps may stay.
  private func belongs(_ window: Window?) -> Bool {
    guard case .open(let windows, let behind) = state else { return true }
    guard let window else { return false }
    return windows.contains(window)
      || !behind.contains(window.id) && windows.contains { $0.app == window.app }
  }

  /// On an empty workspace, macOS keeps the last app active although its window is
  /// hidden, and AeroSpace would not notice when that app is selected again. So
  /// this program, which has no windows, becomes the active one.
  private func deselect() {
    guard let active = NSWorkspace.shared.frontmostApplication?.processIdentifier,
      !last.windows(of: active).isEmpty
    else { return }
    DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) }
  }
}

/// What AeroSpace shows right now. Always asked for again, because events can
/// arrive after things have changed.
private struct Snapshot {
  private(set) var mode = ""
  private(set) var workspace = ""
  private(set) var selected: Window?
  private var all: [(window: Window, workspace: String, layout: String)] = []

  init(_ aerospace: AeroSpace) {
    let lines = aerospace.run(
      "list-modes --current",
      "list-workspaces --focused",
      "list-windows --focused --format %{window-id}",
      "list-windows --all --format "
        + "'%{window-id} %{window-id-native} %{app-pid} %{workspace} %{window-layout}'")
    guard lines.count > 1 else { return }
    mode = lines[0]
    workspace = lines[1]
    for line in lines.dropFirst(2) {
      let words = line.split(separator: " ").map(String.init)
      guard words.count == 5, let id = Int(words[0]), let native = Int(words[1]),
        let app = pid_t(words[2])
      else { continue }
      all.append((Window(id: id, native: native, app: app), words[3], words[4]))
    }
    // No such line on an empty workspace.
    if lines.count > 2, let id = Int(lines[2]) { selected = all.first { $0.window.id == id }?.window }
  }

  func windows(on workspace: String) -> [Window] {
    all.filter { $0.workspace == workspace }.map(\.window)
  }

  func windows(of app: pid_t) -> [Window] { all.map(\.window).filter { $0.app == app } }

  func isFloating(_ id: Int, on workspace: String) -> Bool {
    all.contains { $0.window.id == id && $0.workspace == workspace && $0.layout == "floating" }
  }
}
