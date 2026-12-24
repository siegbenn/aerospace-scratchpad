import Foundation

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
    var bundle = "" // the app's identifier

    var isFloating: Bool { layout == "floating" }
    /// Minimized, in a hidden app or in macOS's own full screen.
    var isHidden: Bool { layout.hasPrefix("macos") }
    var isInHiddenApp: Bool { layout == "macos_native_window_of_hidden_app" }
  }

  var mode = Mode.main
  var workspace = "1"
  var selected: Window?
  var windows: [Placed] = []
  var activeApp: Int32?
  var area = CGRect.zero // without the menu bar, from the top left
  /// Of the windows that `Scratchpad.unread` names, once they are where they belong.
  var frames: [Window: CGRect] = [:]
  var time: TimeInterval = 0

  func windows(on workspace: String) -> [Window] {
    windows.filter { $0.workspace == workspace }.map(\.window)
  }

  func isFloating(_ window: Window, on workspace: String) -> Bool {
    windows.contains { $0.window == window && $0.workspace == workspace && $0.isFloating }
  }
}

enum Event {
  case changed // a window, workspace or mode, in any way
  case activated(app: Int32) // before AeroSpace has reacted to it
  case quiet // nothing has happened for a moment, so windows are where you left them
  case caught(id: Int) // the answer to `Action.catchSelected`
  case appKey(app: Int32?, bundle: String) // nil if it is not running
  case toggle // Super + S
  case take(to: String?) // nil for the current workspace
  case back, next
  case floating // the next floating window
  case reveal(Window) // one that you cannot see
  case focus(Direction), swap(Direction)
  case fill, grow, shrink, resetSize
}

/// There is no plain "move": a window that is moved without being split ends up as
/// another column, so tiling always does both.
enum Action: Equatable {
  // For AeroSpace
  case float(Int, on: String)
  case tile(Int, on: String, follow: Bool)
  case select(Int)
  case show(workspace: String)
  case mode(Mode)
  case catchSelected(to: String)
  // For macOS
  case place([Placement], above: [Window])
  case raise([Window], above: [Window])
  case unminimize(Window)
  case openApp
  case deselectApp
}

struct Placement: Equatable {
  let window: Window
  let frame: CGRect? // nil to leave it where it is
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

  private(set) var layout: Layout
  // Kept while closed, so that windows come back as they were.
  private var order: [Window] = []
  private var recent: [Window] = [] // its windows, the last one selected first

  private var starts: AppStarts

  // Windows you selected outside the scratchpad, the last one first.
  private var used: [Window] = []

  private var seen: Set<Window> // in the last look
  private var hidden: Set<Window> = [] // by a locked screen

  /// The last run may have ended with the scratchpad open.
  init(
    _ now: Desktop, leftOpen: [Int], filled: Int? = nil, frames: [Window: CGRect] = [:],
    homes: [String: String] = [:]
  ) {
    starts = AppStarts(homes: homes, now)
    seen = Set(now.windows.map(\.window))
    layout = Layout(frames: frames.filter { [seen] in seen.contains($0.key) })
    if now.workspace != scratchpadWorkspace { workspace = now.workspace }
    let left = now.windows(on: workspace).filter { leftOpen.contains($0.id) }
    if now.mode == .scratchpad, !left.isEmpty {
      state = .open(
        windows: left, behind: Set(now.windows(on: workspace)).subtracting(left))
      layout.filled = left.first { $0.id == filled }
    }
  }

  mutating func handle(_ event: Event, _ now: Desktop) -> [Action] {
    if case .quiet = event { noticeFrames(now, isQuiet: true) } else { noticeFrames(now) }
    switch (event, state) {
    case (.changed, _): return changed(now)
    case (.quiet, _): return []

    // AeroSpace is about to show the scratchpad's workspace and hide this one. A
    // command stops that if it comes in between, so this does not look first.
    case (.activated(let app), .closed):
      let isWaiting = now.windows(on: scratchpadWorkspace).contains { $0.app == app }
      return isWaiting && windowOutside(app, now) == nil ? [.catchSelected(to: workspace)] : []
    case (.caught(let id), .closed):
      guard let window = now.windows(on: scratchpadWorkspace).first(where: { $0.id == id })
      else { return [] }
      return open(selecting: window, now)

    case (.toggle, .closed):
      // You may have gone to another workspace just before.
      let before = now.workspace == workspace ? [] : react(now)
      guard state == .closed, let window = nextWaiting(now) else { return before }
      return before + open(selecting: window, now)
    case (.toggle, .open): return close(now)

    case (.appKey(let app, let bundle), _): return appKey(app, bundle, now)
    // Closes first, as this may be the workspace you are on.
    case (.back, _): return previousWorkspace.map { close(now) + [.show(workspace: $0)] } ?? []
    case (.next, _): return next(now)
    case (.floating, _): return nextFloating(now)
    case (.reveal(let window), _): return close(now) + reveal(window, now)

    case (.take(let target), .open(let windows, _)):
      guard let selected = now.selected, windows.contains(selected) else { return [] }
      state = .closed
      // The order matters: AeroSpace tiles a floating window beside the last one
      // used, but not while that is another floating window.
      return putAway(windows.filter { $0 != selected }, now) + switchMode(to: .main, now)
        + [.tile(selected.id, on: target ?? workspace, follow: true)]

    case (.focus(let direction), .open(let windows, _)):
      guard let selected = now.selected,
        let neighbor = layout.neighbor(of: selected, direction, among: windows)
      else { return [] }
      return [.select(neighbor.id)]

    case (.swap(let direction), .open(let windows, _)):
      guard let selected = now.selected,
        let neighbor = layout.neighbor(of: selected, direction, among: windows)
      else { return [] }
      return arrange([selected, neighbor], now) { $0.swap(selected, neighbor, in: now.area) }

    case (.fill, .open(let windows, _)):
      guard let selected = now.selected, windows.contains(selected) else { return [] }
      let isFilled = layout.filled == selected
      return arrange([selected], now) { $0.filled = isFilled ? nil : selected }
    case (.grow, .open): return arrangeSelected(now) { $0.resize($1, by: Layout.step, in: now.area) }
    case (.shrink, .open): return arrangeSelected(now) { $0.resize($1, by: -Layout.step, in: now.area) }
    case (.resetSize, .open): return arrangeSelected(now) { $0.reset($1, in: now.area) }

    // These keys only exist while it is open, but it may just have closed.
    case (.take, .closed), (.focus, .closed), (.swap, .closed), (.fill, .closed),
      (.grow, .closed), (.shrink, .closed), (.resetSize, .closed),
      // Already open: `changed` follows and decides.
      (.activated, .open), (.caught, .open):
      return []
    }
  }

  // MARK: Where its windows are

  /// The windows whose frames matter now: the open ones, which you may have moved, and
  /// new ones, for their size.
  func unread(_ now: Desktop) -> [Window] {
    var open: [Window] = []
    if case .open(let windows, _) = state, now.workspace == workspace { open = windows }
    return open.filter { now.isFloating($0, on: workspace) }
      + now.windows(on: scratchpadWorkspace).filter { layout.frames[$0] == nil }
  }

  private mutating func noticeFrames(_ now: Desktop, isQuiet: Bool = false) {
    for window in unread(now) {
      guard let frame = now.frames[window] else { continue }
      if now.isFloating(window, on: workspace) {
        layout.keep(frame, for: window, isQuiet: isQuiet)
      } else {
        layout.add(window, size: frame.size, in: now.area)
      }
    }
  }

  private mutating func use(_ window: Window) {
    recent = [window] + recent.filter { $0 != window }
  }

  // MARK: Something changed

  private mutating func changed(_ now: Desktop) -> [Action] {
    noticeHidden(now)
    if isWaiting(now) { return [] }

    if now.workspace != scratchpadWorkspace, state == .closed, let selected = now.selected {
      let left = seen.union(hidden).subtracting([selected])
      used = [selected] + used.filter(left.contains)
    }

    // A starting app's windows belong on its workspace, before any other rule. If that
    // is this one, they are behind the scratchpad and do not join it.
    let new = starts.arrivals(now, hidden: hidden)
    if case .open(let windows, let behind) = state {
      let here = new.filter { starts.homes[$0.bundle] == workspace }
      state = .open(windows: windows, behind: behind.union(here.map(\.window)))
    }
    let arrivals = new.filter { starts.homes[$0.bundle] != $0.workspace }
    // The app you are waiting for, if any. Others open in the background.
    let opening = arrivals.last { $0.window == now.selected }
      ?? arrivals.last { $0.window.app == now.activeApp }
    // The other rules do not see the ones on their way elsewhere.
    var rest = now
    rest.windows.removeAll { placed in arrivals.contains { $0.window == placed.window } }
    guard let opening else { return arrivals.map(sendHome) + react(rest) }

    let own = arrivals.filter { $0.bundle == opening.bundle }
    let others = arrivals.filter { $0.bundle != opening.bundle }.map(sendHome)
    // Notice another workspace first, if you went to one at the same time.
    let before = now.workspace == workspace ? [] : react(rest)

    if starts.homes[opening.bundle] == scratchpadWorkspace {
      var waiting = now
      for i in waiting.windows.indices where own.contains(where: { $0.window == waiting.windows[i].window }) {
        waiting.windows[i].workspace = scratchpadWorkspace
      }
      return others + before + open(selecting: opening.window, waiting)
    }
    // The selected one last, to follow it there.
    return others + before + close(now)
      + own.filter { $0.window != opening.window }.map(sendHome) + follow(opening)
  }

  /// A locked screen hides all windows, and AeroSpace puts them back one app at a time.
  /// You close them one app at a time, so these are not closed.
  private mutating func noticeHidden(_ now: Desktop) {
    let here = Set(now.windows.map(\.window))
    let gone = seen.subtracting(here)
    let isLastOne = state != .closed && seen.count == 1 // more likely you closed it
    if here.isEmpty && !isLastOne || Set(gone.map(\.app)).count > 1 { hidden.formUnion(gone) }
    hidden.subtract(here)
    let closed = gone.subtracting(hidden)
    recent.removeAll(where: closed.contains)
    layout.forget(closed)
    seen = here
  }

  /// Whether to leave the scratchpad open until its windows are back. Not if you do
  /// something else, as one may never come back.
  private func isWaiting(_ now: Desktop) -> Bool {
    guard case .open(let windows, _) = state else { return false }
    return windows.contains(where: hidden.contains) && now.mode == .scratchpad
      && now.workspace == workspace && !now.windows.contains(where: starts.isNew)
  }

  private func sendHome(_ placed: Desktop.Placed) -> Action {
    let home = starts.homes[placed.bundle]!
    return home == scratchpadWorkspace || placed.isFloating
      ? .float(placed.window.id, on: home) : .tile(placed.window.id, on: home, follow: false)
  }

  private func follow(_ placed: Desktop.Placed) -> [Action] {
    let (id, home) = (placed.window.id, starts.homes[placed.bundle]!)
    return placed.isFloating
      ? [.float(id, on: home), .select(id)] : [.tile(id, on: home, follow: true)]
  }

  private mutating func react(_ now: Desktop) -> [Action] {
    // Its own workspace is never shown.
    if now.workspace == scratchpadWorkspace {
      let window = now.selected ?? now.windows(on: scratchpadWorkspace).first
      if state == .closed, now.mode == .main, let window,
        let outside = windowOutside(window.app, now)
      { return [.select(outside.id)] }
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

  /// An app goes to its window on a workspace, if it has one, and not to the scratchpad.
  /// macOS often picks the other one, also when you are at the right one already.
  private func windowOutside(_ app: Int32, _ now: Desktop) -> Window? {
    let outside = now.windows
      .filter { $0.window.app == app && $0.workspace != scratchpadWorkspace && !$0.isHidden }
      .map(\.window)
    return used.first(where: outside.contains) ?? outside.first
  }

  private mutating func closedChanged(_ now: Desktop) -> [Action] {
    guard now.mode == .scratchpad else { return [] }
    return nextWaiting(now).map { open(selecting: $0, now) } ?? [.mode(.main)]
  }

  /// The window to select when it opens.
  private func nextWaiting(_ now: Desktop) -> Window? {
    lastUsed(of: now.windows(on: scratchpadWorkspace))
  }

  private func lastUsed(of windows: [Window]) -> Window? {
    recent.first(where: windows.contains) ?? windows.first
  }

  private mutating func openChanged(
    _ now: Desktop, _ windows: [Window], _ behind: Set<Window>
  ) -> [Action] {
    guard now.mode == .scratchpad, let selected = now.selected else { return close(now) }
    // Some may have been closed, sent back or moved. New ones from its apps join it.
    let apps = Set(windows.map(\.app))
    let joining = now.windows.filter {
      $0.workspace == workspace && !$0.isHidden && apps.contains($0.window.app)
        && !behind.contains($0.window) && !windows.contains($0.window)
    }
    let current =
      windows.filter { now.isFloating($0, on: workspace) } + joining.map(\.window)
    guard current.contains(selected) else {
      state = .open(windows: current, behind: behind)
      return joining.map { .float($0.window.id, on: scratchpadWorkspace) } + close(now)
    }

    use(selected)
    let isFilled = layout.filled == nil || layout.filled == selected
    if current == windows, isFilled { return [] }
    state = .open(windows: current, behind: behind)
    // The others stay where they are, and so do new ones.
    let back = !isFilled || !joining.isEmpty ? unfill() : []
    return joining.map { .float($0.window.id, on: workspace) } + [place(back, now)]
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
    use(selected)
    let back = unfill()

    return waiting.map { .float($0.id, on: workspace) } + [.select(selected.id)]
      + switchMode(to: .scratchpad, now) + [place(waiting + back, now)]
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
    return windows.filter { now.isFloating($0, on: workspace) }
      .map { .float($0.id, on: scratchpadWorkspace) }
  }

  /// Leaves it alone if Super + S already did, so that a quick second press counts.
  private func switchMode(to mode: Mode, _ now: Desktop) -> [Action] {
    now.mode == mode ? [] : [.mode(mode)]
  }

  // MARK: Keys

  private mutating func appKey(_ app: Int32?, _ bundle: String, _ now: Desktop) -> [Action] {
    guard let app, now.windows.contains(where: { $0.window.app == app }) else {
      // Go where it starts first, so that its window never shows anywhere else.
      let home = starts.homes[bundle].flatMap { $0 == scratchpadWorkspace || $0 == workspace ? nil : $0 }
      return close(now) + (home.map { [.show(workspace: $0)] } ?? []) + [.openApp]
    }
    if case .open(let windows, _) = state {
      let own = windows.filter { $0.app == app }
      if let window = lastUsed(of: own) {
        return [.select(window.id)]
      }
    }
    // Before the app becomes active, so that AeroSpace never shows the scratchpad's
    // workspace. An app that also has a window elsewhere goes to that.
    let waiting = now.windows(on: scratchpadWorkspace).filter { $0.app == app }
    if windowOutside(app, now) == nil, let window = lastUsed(of: waiting) {
      return open(selecting: window, now)
    }
    return close(now) + [.openApp]
  }

  private mutating func next(_ now: Desktop) -> [Action] {
    let used = Set(now.windows.map(\.workspace)).subtracting([scratchpadWorkspace]).sorted()
    let next = used.first { $0 > workspace } ?? used.first
    return next.map { close(now) + [.show(workspace: $0)] } ?? []
  }

  /// Selects each floating window in turn and then the tiled one used last. Tiled ones
  /// can cover them, so this brings all to the front. While the scratchpad is open, it
  /// goes through its windows, which are in front already.
  private func nextFloating(_ now: Desktop) -> [Action] {
    if case .open(let windows, _) = state {
      let i = windows.firstIndex { $0 == now.selected } ?? -1
      return windows.isEmpty ? [] : [.select(windows[(i + 1) % windows.count].id)]
    }
    let here = now.windows.filter { $0.workspace == workspace && !$0.isHidden }
    let floating = here.filter(\.isFloating).map(\.window).sorted { $0.id < $1.id }
    let tiled = here.filter { !$0.isFloating }.map(\.window)
    guard let first = floating.first else { return [] }

    var next = first
    if let i = floating.firstIndex(where: { $0 == now.selected }) {
      if i + 1 < floating.count {
        next = floating[i + 1]
      } else if let last = used.first(where: tiled.contains) ?? tiled.first {
        return [.select(last.id)]
      }
    }
    return [.select(next.id), .raise(floating.filter { $0 != next } + [next], above: tiled)]
  }

  private func reveal(_ window: Window, _ now: Desktop) -> [Action] {
    guard now.windows.contains(where: { $0.window == window }) else { return [.unminimize(window)] }
    let others = now.windows(on: workspace).filter { $0 != window }
    return [.select(window.id), .raise([window], above: others)]
  }

  /// Changes these windows only, and the one that filled the screen.
  private mutating func arrange(
    _ windows: [Window], _ now: Desktop, _ change: (inout Layout) -> Void
  ) -> [Action] {
    let back = unfill()
    change(&layout)
    return [place(windows + back, now)]
  }

  private mutating func arrangeSelected(
    _ now: Desktop, _ change: (inout Layout, Window) -> Void
  ) -> [Action] {
    guard case .open(let windows, _) = state, let selected = now.selected,
      windows.contains(selected)
    else { return [] }
    return arrange([selected], now) { change(&$0, selected) }
  }

  /// The window that has to go back to its own frame, if any.
  private mutating func unfill() -> [Window] {
    defer { layout.filled = nil }
    return layout.filled.map { [$0] } ?? []
  }

  /// Puts these windows where they belong. All of them come to the front, in the order
  /// they were used, as they can cover each other.
  private func place(_ moved: [Window], _ now: Desktop) -> Action {
    guard case .open(let windows, let behind) = state else { return .place([], above: []) }
    let used = recent.reversed().filter(windows.contains)
    return .place(
      (windows.filter { !used.contains($0) } + used).map {
        Placement(window: $0, frame: moved.contains($0) ? layout.frame(of: $0, in: now.area) : nil)
      },
      above: behind.sorted { $0.id < $1.id })
  }
}
