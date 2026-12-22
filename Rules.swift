import CoreGraphics

// Every rule about the scratchpad's windows, as a state machine. It only decides:
// given an event and what is on screen, it returns what to do. Nothing here talks to
// AeroSpace or macOS, so tests/main.swift can check all of it. README.md has the
// same rules in words.

let scratchpadWorkspace = "S"

enum Mode: String { case main, scratchpad }
enum Direction: String { case left, down, up, right }

struct Window: Hashable {
  let id: Int
  let native: Int // macOS's number, which differs in apps with tabs
  let app: Int32
}

/// What is on screen.
struct Desktop {
  struct Placed {
    var window: Window
    var workspace: String
    var layout: String
  }

  var mode = Mode.main
  var workspace = "1"
  var selected: Window?
  var windows: [Placed] = []
  var activeApp: Int32?
  var area = CGRect.zero // without the menu bar, from the top left

  func windows(on workspace: String) -> [Window] {
    windows.filter { $0.workspace == workspace }.map(\.window)
  }

  func layout(of window: Window, on workspace: String) -> String? {
    windows.first { $0.window == window && $0.workspace == workspace }?.layout
  }
}

enum Event {
  case changed // a window, workspace or mode, in any way
  case activated(app: Int32) // before AeroSpace has reacted to it
  case caught(id: Int) // the answer to `Action.catchSelected`
  case appKey(app: Int32?) // nil if it is not running
  case take(to: String?) // nil for the current workspace
  case back, next
  case focus(Direction), swap(Direction)
  case fill, grow, shrink, resetSize, turn
}

enum Action: Equatable {
  // For AeroSpace
  case float(Int)
  case move(Int, to: String)
  case select(Int)
  case show(workspace: String)
  case mode(Mode)
  case tileSelected(on: String?)
  case catchSelected(to: String)
  // For macOS
  case place([Placement], above: [Window])
  case openApp
  case deselectApp
}

struct Placement: Equatable {
  let window: Window
  let frame: CGRect
}

struct Scratchpad {
  enum State: Equatable {
    case closed
    /// `behind` is what was on the workspace already.
    case open(windows: [Window], behind: Set<Window>)
  }

  private(set) var state = State.closed
  // Ordinary workspaces only.
  private(set) var workspace = "1"
  private(set) var previousWorkspace: String?

  private var layout = Layout()
  // Kept while closed, so that windows come back where they were.
  private var order: [Window] = []
  private var lastSelected: Window?

  /// The last run may have ended with the scratchpad open.
  init(_ now: Desktop, leftOpen: [Int]) {
    if now.workspace != scratchpadWorkspace { workspace = now.workspace }
    let left = now.windows(on: workspace).filter { leftOpen.contains($0.id) }
    if now.mode == .scratchpad, !left.isEmpty {
      state = .open(
        windows: left, behind: Set(now.windows(on: workspace)).subtracting(left))
    }
  }

  mutating func handle(_ event: Event, _ now: Desktop) -> [Action] {
    switch (event, state) {
    case (.changed, _): return changed(now)

    // AeroSpace is about to show the scratchpad's workspace and hide this one. A
    // command stops that if it comes in between, so this does not look first.
    case (.activated(let app), .closed):
      let isWaiting = now.windows(on: scratchpadWorkspace).contains { $0.app == app }
      return isWaiting ? [.catchSelected(to: workspace)] : []
    case (.caught(let id), .closed):
      guard let window = now.windows(on: scratchpadWorkspace).first(where: { $0.id == id })
      else { return [] }
      return open(selecting: window, now)

    case (.appKey(let app), _): return appKey(app, now)
    case (.back, _): return previousWorkspace.map { [.show(workspace: $0)] } ?? []
    case (.next, _): return next(now)

    case (.take(let target), .open(let windows, _)):
      guard let selected = now.selected, windows.contains(selected) else { return [] }
      state = .closed
      // The order matters: AeroSpace tiles a floating window beside the last one
      // used, but not while that is another floating window.
      return putAway(windows.filter { $0 != selected }, now)
        + [.tileSelected(on: target)] + switchMode(to: .main, now)

    case (.focus(let direction), .open(let windows, _)):
      guard let selected = now.selected,
        let neighbor = layout.neighbor(of: selected, direction, among: windows, in: now.area)
      else { return [] }
      return [.select(neighbor.id)]

    case (.swap(let direction), .open(var windows, let behind)):
      guard let selected = now.selected,
        let neighbor = layout.neighbor(of: selected, direction, among: windows, in: now.area),
        let a = windows.firstIndex(of: selected), let b = windows.firstIndex(of: neighbor)
      else { return [] }
      windows.swapAt(a, b)
      state = .open(windows: windows, behind: behind)
      return [place(now)]

    case (.fill, .open):
      layout.filled = layout.filled == now.selected ? nil : now.selected
      return [place(now)]
    case (.grow, .open): return resize(to: layout.size + 0.08, now)
    case (.shrink, .open): return resize(to: layout.size - 0.08, now)
    case (.resetSize, .open): return resize(to: Layout().size, now)
    case (.turn, .open):
      layout.isStacked.toggle()
      return [place(now)]

    // These keys only exist while it is open, but it may just have closed.
    case (.take, .closed), (.focus, .closed), (.swap, .closed), (.fill, .closed),
      (.grow, .closed), (.shrink, .closed), (.resetSize, .closed), (.turn, .closed),
      // Already open: `changed` follows and decides.
      (.activated, .open), (.caught, .open):
      return []
    }
  }

  // MARK: Something changed

  private mutating func changed(_ now: Desktop) -> [Action] {
    // Its own workspace is never shown.
    if now.workspace == scratchpadWorkspace {
      let window = now.selected ?? now.windows(on: scratchpadWorkspace).first
      return window.map { open(selecting: $0, now) } ?? [.show(workspace: workspace)]
    }

    var actions: [Action] = []
    if now.workspace != workspace {
      let wasOpen = state != .closed
      actions = close(now)
      previousWorkspace = workspace
      workspace = now.workspace
      if !wasOpen { actions += closedChanged(now) }
    } else if case .open(let windows, let behind) = state {
      actions = openChanged(now, windows, behind)
    } else {
      actions = closedChanged(now)
    }

    // On an empty workspace, macOS keeps the last app active although its window is
    // hidden, and AeroSpace would not notice when that app is selected again.
    if now.selected == nil, now.windows.contains(where: { $0.window.app == now.activeApp }) {
      actions.append(.deselectApp)
    }
    return actions
  }

  private mutating func closedChanged(_ now: Desktop) -> [Action] {
    guard now.mode == .scratchpad else { return [] }
    let waiting = now.windows(on: scratchpadWorkspace)
    let window = waiting.first { $0 == lastSelected } ?? waiting.first
    return window.map { open(selecting: $0, now) } ?? [.mode(.main)]
  }

  private mutating func openChanged(
    _ now: Desktop, _ windows: [Window], _ behind: Set<Window>
  ) -> [Action] {
    guard now.mode == .scratchpad, let selected = now.selected else { return close(now) }
    // Some may have been closed, sent back or moved.
    let left = windows.filter { now.layout(of: $0, on: workspace) == "floating" }

    if left.contains(selected) {
      lastSelected = selected
      let isFilled = layout.filled == nil || layout.filled == selected
      if left == windows, isFilled { return [] }
      if !isFilled { layout.filled = nil }
      state = .open(windows: left, behind: behind)
      return [place(now)]
    }

    // A new window from one of its apps joins it.
    let isNew = !behind.contains(selected) && !windows.contains(selected)
    let kind = now.layout(of: selected, on: workspace) ?? ""
    if isNew, !kind.hasPrefix("macos"), windows.contains(where: { $0.app == selected.app }) {
      lastSelected = selected
      layout.filled = nil
      state = .open(windows: left + [selected], behind: behind)
      return (kind == "floating" ? [] : [.float(selected.id)]) + [place(now)]
    }
    return close(now)
  }

  // MARK: Opening and closing

  /// Opens over the current workspace. If already open, adds the waiting windows.
  private mutating func open(selecting selected: Window, _ now: Desktop) -> [Action] {
    let here = now.windows(on: workspace)
    let waiting = now.windows(on: scratchpadWorkspace)
    var windows = order.filter(waiting.contains) + waiting.filter { !order.contains($0) }
    var behind = Set(here)
    if case .open(let current, let currentBehind) = state {
      windows = current.filter(here.contains) + windows
      behind = currentBehind
    }
    state = .open(windows: windows, behind: behind)
    lastSelected = selected
    layout.filled = nil

    let bringOver = waiting.flatMap { window -> [Action] in
      let isFloating = now.layout(of: window, on: scratchpadWorkspace) == "floating"
      return (isFloating ? [] : [.float(window.id)]) + [.move(window.id, to: workspace)]
    }
    return bringOver + [.select(selected.id)] + switchMode(to: .scratchpad, now) + [place(now)]
  }

  private mutating func close(_ now: Desktop) -> [Action] {
    guard case .open(let windows, _) = state else { return [] }
    state = .closed
    return putAway(windows, now) + switchMode(to: .main, now)
  }

  /// Leaves windows that were tiled or moved elsewhere in some other way.
  private mutating func putAway(_ windows: [Window], _ now: Desktop) -> [Action] {
    order = windows
    layout.filled = nil
    return windows.filter { now.layout(of: $0, on: workspace) == "floating" }
      .map { .move($0.id, to: scratchpadWorkspace) }
  }

  /// Leaves it alone if Super + S already did, so that a quick second press counts.
  private func switchMode(to mode: Mode, _ now: Desktop) -> [Action] {
    now.mode == mode ? [] : [.mode(mode)]
  }

  // MARK: Keys

  private mutating func appKey(_ app: Int32?, _ now: Desktop) -> [Action] {
    guard let app else { return close(now) + [.openApp] }
    if case .open(let windows, _) = state {
      let own = windows.filter { $0.app == app }
      if let window = own.first(where: { $0 == lastSelected }) ?? own.first {
        return [.select(window.id)]
      }
    }
    // Before the app becomes active, so that AeroSpace never shows the scratchpad's
    // workspace. An app that also has a window elsewhere goes to that.
    let waiting = now.windows(on: scratchpadWorkspace).filter { $0.app == app }
    let isElsewhere = now.windows.contains {
      $0.window.app == app && $0.workspace != scratchpadWorkspace
    }
    if !isElsewhere, let window = waiting.first(where: { $0 == lastSelected }) ?? waiting.first {
      return open(selecting: window, now)
    }
    return close(now) + [.openApp]
  }

  private func next(_ now: Desktop) -> [Action] {
    let used = Set(now.windows.map(\.workspace)).subtracting([scratchpadWorkspace]).sorted()
    let next = used.first { $0 > workspace } ?? used.first
    return next.map { [.show(workspace: $0)] } ?? []
  }

  private mutating func resize(to size: CGFloat, _ now: Desktop) -> [Action] {
    layout.size = min(max(size, 0.44), 1)
    return [place(now)]
  }

  private func place(_ now: Desktop) -> Action {
    guard case .open(let windows, let behind) = state else { return .place([], above: []) }
    // The selected one last, so that it ends up in front.
    let placements = layout.placements(of: windows, in: now.area)
    let selected = placements.filter { $0.window == lastSelected }
    return .place(
      placements.filter { $0.window != lastSelected } + selected,
      above: behind.sorted { $0.id < $1.id })
  }
}

/// How the open scratchpad's windows are arranged.
struct Layout {
  var size: CGFloat = 0.84 // of the screen
  var isStacked = false
  var filled: Window? // covers the whole screen

  func placements(of windows: [Window], in area: CGRect) -> [Placement] {
    let inset = (1 - size) / 2
    let frames = tiles(
      windows.count, in: area.insetBy(dx: area.width * inset, dy: area.height * inset),
      sideBySide: !isStacked)
    return zip(windows, frames).map {
      Placement(window: $0, frame: $0 == filled ? area : $1.integral)
    }
  }

  /// The nearest window on that side.
  func neighbor(
    of window: Window, _ direction: Direction, among windows: [Window], in area: CGRect
  ) -> Window? {
    var layout = self
    layout.filled = nil
    let all = layout.placements(of: windows, in: area)
    guard let from = all.first(where: { $0.window == window })?.frame else { return nil }
    func distance(_ to: CGRect) -> CGFloat {
      switch direction {
      case .left: from.minX - to.maxX
      case .right: to.minX - from.maxX
      case .up: from.minY - to.maxY
      case .down: to.minY - from.maxY
      }
    }
    func overlap(_ to: CGRect) -> CGFloat {
      switch direction {
      case .left, .right: min(from.maxY, to.maxY) - max(from.minY, to.minY)
      case .up, .down: min(from.maxX, to.maxX) - max(from.minX, to.minX)
      }
    }
    return all.filter { distance($0.frame) >= 0 && overlap($0.frame) > 0 }
      .min { distance($0.frame) < distance($1.frame) }?.window
  }

  /// Each window halves what is left, like the tiled workspaces.
  private func tiles(_ count: Int, in area: CGRect, sideBySide: Bool) -> [CGRect] {
    guard count > 1 else { return count == 1 ? [area] : [] }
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
      rest.origin.y = first.maxY + gap
    }
    return [first] + tiles(count - 1, in: rest, sideBySide: !sideBySide)
  }
}
