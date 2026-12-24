import Foundation

/// From commands.nix, through package.nix.
let split = command("SPLIT")
let move = command("MOVE")
let closeAndGo = command("GO")

private func command(_ name: String) -> String {
  guard let text = ProcessInfo.processInfo.environment[name] else {
    fail("\(name) is not set. `nix flake check` runs these tests.")
  }
  return text
}

/// A window, or a row or column of nodes.
final class Node {
  let window: Window?
  var isColumn: Bool
  var children: [Node] = []
  weak var parent: Node?

  init(_ window: Window? = nil, isColumn: Bool = false) {
    self.window = window
    self.isColumn = isColumn
  }

  var index: Int { parent!.children.firstIndex { $0 === self }! }
  var leaves: [Node] { window == nil ? children.flatMap(\.leaves) : [self] }

  func insert(_ node: Node, at index: Int? = nil) {
    node.remove()
    children.insert(node, at: index ?? children.count)
    node.parent = self
  }
  func remove() {
    if parent != nil { parent!.children.remove(at: index) }
    parent = nil
  }

  /// After each command, AeroSpace removes groups of none and of one.
  func normalize() {
    for child in children { child.normalize() }
    guard window == nil else { return }
    for child in children where child.window == nil && child.children.count < 2 {
      let at = child.index
      let only = child.children.first
      child.remove()
      if let only { insert(only, at: at) }
    }
    if parent == nil, children.count == 1, let only = children.first, only.window == nil {
      only.remove()
      isColumn = only.isColumn
      for child in only.children { insert(child) }
    }
  }

  var text: String {
    window.map { "\($0.id)" }
      ?? (isColumn ? "v[" : "h[") + children.map(\.text).joined(separator: " ") + "]"
  }
}

/// Runs the commands that the rules send, the way AeroSpace 0.22.2 does, on trees of
/// windows like its own.
final class FakeAeroSpace {
  private(set) var windows: [Window] = []
  private var bundles: [Int: String] = [:]
  private var tiled: [Int: Node] = [:]
  private var roots: [String: Node] = [:]
  private var floating: [Int: String] = [:]
  private var used: [Int] = [] // window IDs, last used first

  var mode = Mode.main
  var workspace = "1"
  var selected: Window?
  var activeApp: Int32?

  /// When an app becomes active, it can report the window it used last before the one
  /// that was selected.
  var hasEchoes = false
  var echo: Int?
  private var lastOfApp: [Int32: Int] = [:]

  // MARK: Looking

  func root(_ workspace: String) -> Node {
    if roots[workspace] == nil { roots[workspace] = Node() }
    return roots[workspace]!
  }
  func workspace(of id: Int) -> String? {
    floating[id] ?? roots.first { $0.value.leaves.contains { $0.window?.id == id } }?.key
  }
  func lastUsed(on workspace: String, except id: Int? = nil) -> Int? {
    used.first { $0 != id && self.workspace(of: $0) == workspace }
  }
  func placed() -> [Desktop.Placed] {
    windows.map {
      let layout = tiled[$0.id].map { $0.parent!.isColumn ? "v_tiles" : "h_tiles" }
      return .init(
        window: $0, workspace: workspace(of: $0.id)!, layout: layout ?? "floating",
        bundle: bundles[$0.id]!)
    }
  }

  // MARK: Windows that come and go

  func add(_ window: Window, bundle: String, floats: Bool, inBackground: Bool) {
    windows.append(window)
    bundles[window.id] = bundle
    if floats { floating[window.id] = workspace } else { tile(window.id, on: workspace) }
    use(window.id)
    // Its new window rules.
    if FakeMac.homes[bundle] == scratchpadWorkspace {
      _ = run(["layout floating"], window: window.id)
    } else if !floats {
      _ = run([split], window: window.id)
    }
    if !inBackground { select(window.id) }
  }
  func remove(_ id: Int) {
    let old = workspace(of: id)
    windows.removeAll { $0.id == id }
    used.removeAll { $0 == id }
    floating[id] = nil
    tiled.removeValue(forKey: id)?.remove()
    if let old { root(old).normalize() }
    reselect()
  }
  func select(_ id: Int) {
    guard let window = windows.first(where: { $0.id == id }) else { return }
    use(id)
    workspace = workspace(of: id)!
    selected = window
    activate(window)
  }

  private func activate(_ window: Window) {
    let last = lastOfApp[window.app]
    if hasEchoes, activeApp != window.app, workspace != scratchpadWorkspace, let last,
      last != window.id, workspace(of: last) == scratchpadWorkspace
    { echo = last }
    activeApp = window.app
    lastOfApp[window.app] = window.id
  }

  private func use(_ id: Int) { used = [id] + used.filter { $0 != id } }

  /// Selects the last used window that is left on the workspace.
  private func reselect() {
    if let selected, workspace(of: selected.id) == workspace { return }
    selected = lastUsed(on: workspace).flatMap { id in windows.first { $0.id == id } }
    if let selected { activate(selected) }
  }

  /// Beside the last one used, or at the end if that one floats.
  private func tile(_ id: Int, on workspace: String) {
    floating[id] = nil
    let node = Node(windows.first { $0.id == id })
    if let last = lastUsed(on: workspace, except: id).flatMap({ tiled[$0] }) {
      last.parent!.insert(node, at: last.index + 1)
    } else {
      root(workspace).insert(node)
    }
    tiled[id] = node
    use(id)
  }

  // MARK: Locking the screen

  /// Where everything was when the windows went away.
  private var saved: (windows: [Window], floating: [Int: String], used: [Int], trees: [String: Node], selected: Window?)?

  /// macOS hides all windows, which looks as if they were closed.
  func lock() {
    saved = (windows, floating, used, roots.mapValues(copy), selected)
    (windows, floating, used, tiled, roots, selected) = ([], [:], [], [:], [:], nil)
  }

  /// They come back one app at a time, each to where it was. But any command that
  /// can move a window makes AeroSpace forget that, and then they are new to it.
  func comeBack(_ app: Int32) {
    guard let old = saved else {
      fail("a command made AeroSpace forget where the windows were")
    }
    windows += old.windows.filter { $0.app == app }
    let here = Set(windows.map(\.id))
    floating = old.floating.filter { here.contains($0.key) }
    used = old.used.filter(here.contains)
    roots = old.trees.mapValues(copy)
    tiled = [:]
    for root in roots.values {
      for leaf in root.leaves {
        if here.contains(leaf.window!.id) { tiled[leaf.window!.id] = leaf } else { leaf.remove() }
      }
      root.normalize()
    }
    // macOS selects the one you were in as soon as it is there.
    selected = old.selected.flatMap { here.contains($0.id) ? $0 : nil }
    reselect()
  }

  private func copy(_ node: Node) -> Node {
    let new = Node(node.window, isColumn: node.isColumn)
    for child in node.children { new.insert(copy(child)) }
    return new
  }

  // MARK: Commands

  /// Returns what they print.
  func run(_ commands: [String], window: Int? = nil) -> [String] {
    let selects = ["focus", "workspace", "mode"].contains { commands[0].hasPrefix($0 + " ") }
    if !Request(commands: commands).isPlain || !selects { saved = nil }
    var output: [String] = []
    for line in commands {
      var words = line.replacingOccurrences(of: "(", with: " ( ")
        .replacingOccurrences(of: ")", with: " ) ")
        .split(separator: " ").map(String.init)[...]
      _ = either(&words, true, window, &output)
      expect(words.isEmpty, "cannot read: \(line)")
    }
    return output
  }

  private func either(
    _ words: inout ArraySlice<String>, _ isRun: Bool, _ window: Int?, _ output: inout [String]
  ) -> Bool {
    var result = both(&words, isRun, window, &output)
    while words.first == "||" {
      words.removeFirst()
      let next = both(&words, isRun && !result, window, &output)
      result = result || next
    }
    return result
  }
  private func both(
    _ words: inout ArraySlice<String>, _ isRun: Bool, _ window: Int?, _ output: inout [String]
  ) -> Bool {
    var result = one(&words, isRun, window, &output)
    while words.first == "&&" {
      words.removeFirst()
      let next = one(&words, isRun && result, window, &output)
      result = result && next
    }
    return result
  }
  private func one(
    _ words: inout ArraySlice<String>, _ isRun: Bool, _ window: Int?, _ output: inout [String]
  ) -> Bool {
    if words.first == "(" {
      words.removeFirst()
      let result = either(&words, isRun, window, &output)
      expect(words.popFirst() == ")", "missing )")
      return result
    }
    let end = words.firstIndex { ["&&", "||", ")"].contains($0) } ?? words.endIndex
    let command = Array(words[..<end])
    words = words[end...]
    guard isRun else { return false }
    let result = execute(command, window, &output)
    for root in roots.values { root.normalize() }
    reselect()
    return result
  }

  private func execute(_ command: [String], _ window: Int?, _ output: inout [String]) -> Bool {
    var words = Array(command.dropFirst())
    var target = window ?? selected?.id
    if let i = words.firstIndex(of: "--window-id") {
      target = Int(words[i + 1])
      words.removeSubrange(i...i + 1)
    }
    if let id = target, !windows.contains(where: { $0.id == id }) { return false }

    switch (command[0], words) {
    case ("workspace", _):
      workspace = words[0]
      return true
    case ("mode", _):
      mode = Mode(rawValue: words[0])!
      return true
    case ("list-windows", ["--focused", "--format", "%{window-id}"]):
      if let selected { output.append("\(selected.id)") }
      return selected != nil
    default: break
    }

    guard let id = target else { return false }
    let node = tiled[id]
    switch (command[0], words) {
    case ("focus", []):
      select(id)
    case ("test", ["%{workspace}", "=", words.last!]):
      return workspace(of: id) == words.last
    case ("test", ["%{window-layout}", "=", words.last!]):
      return (node.map { $0.parent!.isColumn ? "v_tiles" : "h_tiles" } ?? "floating") == words.last
    case ("test", ["%{window-layout}", "~=", "'^[hv]_'"]):
      return node != nil

    case ("move-node-to-workspace", _):
      let to = words.last!
      if workspace(of: id) == to { return !words.contains("--fail-if-noop") }
      if let node { root(to).insert(node) } else { floating[id] = to }
      use(id)
      if words.contains("--focus-follows-window") { select(id) }
    case ("layout", ["floating"]):
      guard let node else { return true }
      floating[id] = workspace(of: id)
      tiled[id] = nil
      node.remove()
      use(id)
    case ("layout", ["tiling"]):
      if node == nil { tile(id, on: floating[id]!) }
    case ("layout", ["h_tiles"]):
      guard let node else { return false }
      node.parent!.isColumn = false

    case ("join-with", _):
      guard var at = node else { return false }
      let isColumn = words == ["up"]
      while let parent = at.parent, parent.isColumn != isColumn || at.index == 0 { at = parent }
      guard let parent = at.parent else { return false }
      let neighbor = parent.children[at.index - 1]
      if neighbor.window == nil {
        join(node!, into: neighbor, isColumn)
      } else {
        let group = Node(isColumn: !parent.isColumn)
        parent.insert(group, at: neighbor.index)
        group.insert(neighbor)
        group.insert(node!)
      }
      use(id)
    case ("resize", ["width", "+0"]):
      guard var at = node else { return false }
      while let parent = at.parent, parent.isColumn { at = parent }
      return (at.parent?.children.count ?? 0) > 1
    default: fail("the stand-in does not know: \(command.joined(separator: " "))")
    }
    return true
  }

  private func join(_ node: Node, into group: Node, _ isColumn: Bool) {
    if group.window != nil {
      group.parent!.insert(node, at: group.index + 1)
    } else if group.isColumn == isColumn {
      group.insert(node, at: 0)
    } else {
      let last = used.lazy.compactMap { id in group.leaves.first { $0.window!.id == id } }.first!
      join(node, into: group.children.first { $0.leaves.contains { $0 === last } }!, isColumn)
    }
  }
}

/// You, AeroSpace and macOS.
struct FakeMac {
  /// App 5 starts on workspace 2, and app 6 in the scratchpad.
  static let homes = ["app5": "2", "app6": scratchpadWorkspace]

  private let aerospace = FakeAeroSpace()
  var pad = Scratchpad(Desktop(), leftOpen: [], homes: Self.homes)
  var now = Desktop(area: CGRect(x: 0, y: 33, width: 1512, height: 949))
  var frames: [Window: CGRect] = [:]
  var openedApp = false
  var raised: [Int] = []
  var inFront: [Int] = [] // the scratchpad's windows, the last one on top
  var unminimized: Int?
  var story: [String] = []
  /// A window that appears after the rules have looked, and before they act.
  var late: (id: Int, app: Int32)?

  private var new: Set<Int> = [] // in this step
  private var firstSeen: [Int32: TimeInterval] = [:]
  private var shouldBeHome: Set<Int> = []
  private var isUneven = false // see `check`
  private var arranged: [Window: CGRect] = [:] // where you put the scratchpad's windows
  private var echoed: Window? // what was selected before an echo
  /// Whether macOS tells the program about it before AeroSpace shows it.
  var echoesAreEarly = false

  var hasEchoes: Bool {
    get { aerospace.hasEchoes }
    set { aerospace.hasEchoes = newValue }
  }

  // MARK: What you do

  mutating func new(
    _ id: Int, app: Int32, floating: Bool = false, inBackground: Bool = false
  ) { new([id], app: app, floating: floating, inBackground: inBackground) }

  mutating func new(
    _ ids: [Int], app: Int32, floating: Bool = false, inBackground: Bool = false
  ) {
    for id in ids { add(id, app: app, floating: floating, inBackground: inBackground) }
    settle()
  }

  /// Without the program noticing yet.
  mutating func add(
    _ id: Int, app: Int32, floating: Bool = false, inBackground: Bool = false
  ) {
    if !now.windows.contains(where: { $0.window.app == app }) { firstSeen[app] = now.time }
    let isStarting = now.time - firstSeen[app]! < AppStarts.duration
    if isStarting, Self.homes["app\(app)"] != nil { shouldBeHome.insert(id) }
    if !floating { noteUneven(on: now.workspace) }
    aerospace.add(
      Window(id: id, native: id + 1000, app: app), bundle: "app\(app)", floats: floating,
      inBackground: inBackground)
    new.insert(id)
    look()
  }

  /// Moves and resizes a window with the mouse.
  mutating func drag(_ id: Int, to frame: CGRect) {
    guard let window = now.windows.first(where: { $0.window.id == id })?.window else { return }
    frames[window] = frame
    arranged[window] = frame
    settle()
  }
  mutating func click(_ id: Int) { aerospace.select(id); settle() }
  mutating func go(_ workspace: String) { you(["workspace \(workspace)"]) }
  /// Super + 1 to 9.
  mutating func goKey(_ workspace: String) {
    let isOpen = now.mode == .scratchpad
    you([isOpen ? closeAndGo.replacingOccurrences(of: "WORKSPACE", with: workspace) : "workspace \(workspace)"])
  }
  /// Super + S.
  mutating func press(_ mode: Mode) {
    if now.mode != mode { key(.toggle) }
  }
  mutating func enter(_ mode: Mode) { you(["mode \(mode.rawValue)"]) }
  mutating func send(_ id: Int) {
    shouldBeHome.remove(id)
    you(["move-node-to-workspace --window-id \(id) \(scratchpadWorkspace)"])
  }
  /// Super + Shift + 1 to 9.
  mutating func moveTo(_ workspace: String) {
    if let id = now.selected?.id { shouldBeHome.remove(id) }
    noteUneven(on: workspace)
    you([move.replacingOccurrences(of: "WORKSPACE", with: workspace)])
  }
  mutating func close(_ id: Int) { aerospace.remove(id); settle() }
  mutating func key(_ event: Event) {
    if case .take = event, let id = now.selected?.id { shouldBeHome.remove(id) }
    run(pad.handle(event, withFrames()))
    switch event {
    case .swap, .grow, .shrink, .resetSize:
      for window in padWindows { arranged[window] = pad.layout.frames[window] }
    default: break
    }
    settle()
  }
  /// What the program reads from the apps for keys, and once things are quiet.
  private func withFrames() -> Desktop {
    var now = now
    for window in pad.unread(now) { now.frames[window] = frames[window] }
    return now
  }
  /// The Dock or Command + Tab. The program may hear of it before AeroSpace acts.
  mutating func activate(_ app: Int32, early: Bool = true) {
    let ids = now.windows.filter { $0.window.app == app }.map(\.window.id)
    guard let id = ids.last else { return }
    let before = now
    aerospace.select(id)
    look()
    if early { run(pad.handle(.activated(app: app), before), before) }
    settle()
  }
  /// Locks the screen for an hour. The apps come back in this order.
  mutating func lock(_ apps: [Int32]) {
    let before = now
    let trees = ["1", "2", "3", "S"].map(tree)
    let wasOpen = pad.state
    aerospace.lock()
    settle()
    now.time += 3600
    for app in apps {
      aerospace.comeBack(app)
      settle()
    }
    must(["1", "2", "3", "S"].map(tree) == trees, "a wake leaves the tiles as they were")
    must(
      Set(now.windows.map { "\($0.window.id) \($0.workspace)" })
        == Set(before.windows.map { "\($0.window.id) \($0.workspace)" }),
      "a wake leaves every window on its workspace")
    must(pad.state == wasOpen && now.mode == before.mode, "a wake leaves the scratchpad as it was")
  }
  mutating func appQuitsWhileLocked(_ app: Int32) {
    let others = Set(now.windows.map(\.window.app)).subtracting([app])
    aerospace.lock()
    settle()
    for other in others.sorted() {
      aerospace.comeBack(other)
      settle()
    }
  }
  mutating func restart() {
    settle()
    if case .open(let windows, _) = pad.state {
      pad = Scratchpad(now, leftOpen: windows.map(\.id), filled: pad.layout.filled?.id,
        frames: pad.layout.frames, homes: Self.homes)
    } else {
      pad = Scratchpad(now, leftOpen: [], frames: pad.layout.frames, homes: Self.homes)
    }
    firstSeen = firstSeen.mapValues { _ in -.infinity }
    settle()
  }

  private mutating func you(_ commands: [String]) {
    _ = aerospace.run(commands)
    settle()
  }

  // MARK: What the rules ask for

  mutating func settle() {
    look()
    let before = now
    let padBefore = padWindows
    for _ in 1...12 {
      let actions = pad.handle(.changed, withFrames())
      if actions.isEmpty, late == nil, deliverEcho() { continue }
      if actions.isEmpty, late == nil {
        if let echoed { must(now.selected == echoed && pad.state == .closed, "an echo opens nothing") }
        echoed = nil
        must(pad.handle(.quiet, withFrames()).isEmpty, "looking does nothing")
        checkOthers(before, padBefore)
        new = []
        return
      }
      run(actions)
    }
    fail("never settles after: \(story.joined(separator: ", "))")
  }

  private mutating func deliverEcho() -> Bool {
    guard let id = aerospace.echo else { return false }
    aerospace.echo = nil
    guard pad.state == .closed, aerospace.workspace(of: id) == scratchpadWorkspace,
      now.windows.first(where: { $0.window.id == id })?.window.app == now.selected?.app
    else { return false }
    let before = now
    echoed = now.selected
    now.time += 0.1
    aerospace.select(id)
    look()
    if echoesAreEarly { run(pad.handle(.activated(app: now.selected!.app), before), before) }
    return true
  }

  private mutating func run(_ actions: [Action], _ seen: Desktop? = nil) {
    if let (id, app) = late {
      late = nil
      add(id, app: app)
    }
    var answer: [String] = []
    for case .tile(_, let workspace, _) in actions { noteUneven(on: workspace) }
    for request in requests(for: actions, split: split) {
      answer = aerospace.run(request.commands, window: request.window)
    }
    look()
    for action in actions {
      switch action {
      case .catchSelected:
        if let id = answer.first.flatMap({ Int($0) }) {
          run(pad.handle(.caught(id: id), seen ?? now))
        }
      case .place(let placements, let behind):
        for item in placements { if let frame = item.frame { frames[item.window] = frame } }
        inFront = placements.map(\.window.id)
        expect(Set(placements.map(\.window)).isDisjoint(with: behind), "behind and in front")
      case .raise(let windows, _): raised = windows.map(\.id)
      case .unminimize(let window): unminimized = window.id
      case .openApp: openedApp = true
      case .deselectApp: aerospace.activeApp = nil
      default: break
      }
    }
    look()
  }

  private mutating func look() {
    now.mode = aerospace.mode
    now.workspace = aerospace.workspace
    now.selected = aerospace.selected
    now.activeApp = aerospace.activeApp
    now.windows = aerospace.placed()
    // AeroSpace keeps the scratchpad's workspace in a corner, and does not put windows
    // back exactly where they were.
    for placed in now.windows {
      let old = frames[placed.window] ?? CGRect(x: 100, y: 100, width: 600, height: 400)
      let isInCorner = old.origin == CGPoint(x: 1511, y: 981)
      frames[placed.window] =
        if placed.workspace == scratchpadWorkspace {
          CGRect(origin: CGPoint(x: 1511, y: 981), size: old.size)
        } else if isInCorner { CGRect(x: 7, y: 41, width: old.width, height: old.height) } else { old }
    }
  }

  func tree(_ workspace: String) -> String { aerospace.root(workspace).text }

  // MARK: What must always be true

  private var padWindows: Set<Window> {
    if case .open(let windows, _) = pad.state { return Set(windows) }
    return []
  }

  private func must(_ condition: Bool, _ rule: String) {
    if condition { return }
    let trees = ["1", "2", "3", "S"].map { "\($0): \(tree($0))" }.joined(separator: "  ")
    fail(
      "\(rule)\nafter: \(story.suffix(8).joined(separator: ", "))\nstate: \(pad.state)\n"
        + "\(trees)  floating: \(now.windows.filter(\.isFloating).map { "\($0.window.id) \($0.bundle) on \($0.workspace)" })\non \(now.workspace), \(now.mode), selected \(now.selected?.id ?? 0)")
  }

  /// The rules only ever move the scratchpad's windows and new ones.
  private func checkOthers(_ before: Desktop, _ padBefore: Set<Window>) {
    let mine = padBefore.union(padWindows)
    for old in before.windows
    where old.workspace != scratchpadWorkspace && !mine.contains(old.window)
      && !new.contains(old.window.id)
    {
      let same = now.windows.first { $0.window == old.window }
      must(
        same?.workspace == old.workspace && same?.isFloating == old.isFloating,
        "window \(old.window.id) is not theirs to move")
    }
  }

  /// AeroSpace itself cannot split the last used window if that one floats: it then
  /// adds a row or column.
  private mutating func noteUneven(on workspace: String) {
    if let id = aerospace.lastUsed(on: workspace), aerospace.root(workspace).leaves.count > 1,
      !aerospace.root(workspace).leaves.contains(where: { $0.window!.id == id })
    { isUneven = true }
  }

  func check() {
    must(now.workspace != scratchpadWorkspace, "the scratchpad's workspace is never shown")
    must(now.workspace == pad.workspace, "the rules know the workspace")
    must(pad.previousWorkspace != scratchpadWorkspace, "going back never leads to it")

    for placed in now.windows where shouldBeHome.contains(placed.window.id) {
      let isThere = placed.workspace == Self.homes[placed.bundle]
      let isOpen = placed.bundle == "app6" && padWindows.contains(placed.window)
      must(isThere || isOpen, "window \(placed.window.id) is where its app starts")
    }
    if !isUneven {
      for workspace in ["1", "2", "3"] {
        func isEven(_ node: Node) -> Bool {
          node.children.count <= 2 && node.children.allSatisfy(isEven)
        }
        must(isEven(aerospace.root(workspace)), "every tiled window splits another")
      }
    }

    switch pad.state {
    case .closed:
      must(now.mode == .main, "closed: main mode")
      let left = now.windows.filter {
        $0.isFloating && $0.workspace != scratchpadWorkspace && inFront.contains($0.window.id)
      }
      must(left.isEmpty, "closed: none of its windows float on a workspace")
    case .open(let windows, let behind):
      must(now.mode == .scratchpad, "open: scratchpad mode")
      must(!windows.isEmpty, "open: has windows")
      must(Set(windows).count == windows.count, "open: no window twice")
      must(now.selected.map(windows.contains) == true, "open: one of its windows is selected")
      must(behind.isDisjoint(with: windows), "open: not also behind")
      for window in windows {
        must(now.isFloating(window, on: now.workspace), "open: they float here")
        let visible = frames[window]!.intersection(now.area)
        must(visible.width >= 40 && visible.height >= 40, "open: they are on screen")
        if pad.layout.filled == window {
          must(frames[window] == now.area, "open: it fills the screen")
        } else if let place = arranged[window] {
          must(frames[window] == place, "open: window \(window.id) is where you put it")
        }
      }
      let apps = Set(windows.map(\.app))
      for window in now.windows(on: now.workspace) where !windows.contains(window) {
        must(behind.contains(window) || !apps.contains(window.app), "open: new ones joined it")
      }
    }
  }
}
