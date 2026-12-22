import Foundation

// Runs the rules against a small stand-in for AeroSpace. First each rule by itself,
// then thousands of random steps, after which what must always be true is checked.
// `just check` runs this.

/// Does what AeroSpace and macOS would, as far as the rules depend on it.
struct FakeMac {
  var now = Desktop(area: CGRect(x: 0, y: 33, width: 1512, height: 949))
  var pad: Scratchpad
  var frames: [Window: CGRect] = [:]
  var recent: [Window] = [] // last used first
  var openedApp = false

  init() { pad = Scratchpad(now, leftOpen: []) }

  // MARK: What you do

  mutating func new(_ id: Int, app: Int32, floating: Bool = false) {
    let window = Window(id: id, native: id + 1000, app: app)
    now.windows.append(
      .init(window: window, workspace: now.workspace, layout: floating ? "floating" : "h_tiles"))
    select(id)
    settle()
  }
  mutating func click(_ id: Int) { select(id); settle() }
  mutating func go(_ workspace: String) { show(workspace); settle() }
  mutating func press(_ mode: Mode) { now.mode = mode; settle() }
  mutating func send(_ id: Int) { move(id, to: scratchpadWorkspace); reselect(); settle() }
  mutating func close(_ id: Int) {
    now.windows.removeAll { $0.window.id == id }
    recent.removeAll { $0.id == id }
    reselect()
    settle()
  }
  mutating func key(_ event: Event) { run(pad.handle(event, now)); settle() }
  /// The Dock or Command + Tab. The program may hear of it before AeroSpace acts.
  mutating func activate(_ app: Int32, early: Bool = true) {
    guard let window = recent.first(where: { $0.app == app }) else { return }
    let before = now
    select(window.id)
    if early { run(pad.handle(.activated(app: app), before), before) }
    settle()
  }

  // MARK: What the rules ask for

  mutating func settle() {
    for _ in 1...10 {
      let actions = pad.handle(.changed, now)
      if actions.isEmpty { return }
      run(actions)
    }
    fail("never settles")
  }

  private mutating func run(_ actions: [Action], _ seen: Desktop? = nil) {
    for action in actions {
      switch action {
      case .float(let id): update(id) { $0.layout = "floating" }
      case .move(let id, let workspace): move(id, to: workspace)
      case .select(let id): select(id)
      case .show(let workspace): show(workspace)
      case .mode(let mode): now.mode = mode
      case .tileSelected(let workspace):
        guard let id = now.selected?.id else { break }
        if let workspace { move(id, to: workspace); now.workspace = workspace }
        update(id) { $0.layout = "h_tiles" }
        select(id)
      case .catchSelected(let workspace):
        guard now.workspace == scratchpadWorkspace, let id = now.selected?.id else { break }
        update(id) { $0.layout = "floating"; $0.workspace = workspace }
        select(id)
        run(pad.handle(.caught(id: id), seen ?? now))
      case .place(let placements, let behind):
        for item in placements { frames[item.window] = item.frame }
        expect(Set(placements.map(\.window)).isDisjoint(with: behind), "behind and in front")
      case .openApp: openedApp = true
      case .deselectApp: now.activeApp = nil
      }
    }
    reselect()
  }

  private mutating func update(_ id: Int, _ change: (inout Desktop.Placed) -> Void) {
    if let i = now.windows.firstIndex(where: { $0.window.id == id }) { change(&now.windows[i]) }
  }
  private mutating func move(_ id: Int, to workspace: String) {
    update(id) { $0.workspace = workspace }
  }
  private mutating func select(_ id: Int) {
    guard let placed = now.windows.first(where: { $0.window.id == id }) else { return }
    recent = [placed.window] + recent.filter { $0 != placed.window }
    now.workspace = placed.workspace
    now.activeApp = placed.window.app
    now.selected = placed.window
  }
  private mutating func show(_ workspace: String) {
    now.workspace = workspace
    reselect()
  }
  /// AeroSpace selects the last used window that is left on the workspace.
  private mutating func reselect() {
    let here = now.windows(on: now.workspace)
    if let selected = now.selected, here.contains(selected) { return }
    now.selected = recent.first(where: here.contains)
    if let selected = now.selected { now.activeApp = selected.app }
  }

  // MARK: What must always be true

  func check(_ story: @autoclosure () -> String) {
    func must(_ condition: Bool, _ rule: String) {
      if !condition { fail("\(rule)\nafter: \(story())\nstate: \(pad.state)\non screen: \(now)") }
    }
    must(now.workspace != scratchpadWorkspace, "the scratchpad's workspace is never shown")
    must(now.workspace == pad.workspace, "the rules know the workspace")
    must(pad.previousWorkspace != scratchpadWorkspace, "going back never leads to it")
    switch pad.state {
    case .closed:
      must(now.mode == .main, "closed: main mode")
      let left = now.windows.filter {
        $0.layout == "floating" && $0.workspace != scratchpadWorkspace && frames[$0.window] != nil
      }
      must(left.isEmpty, "closed: none of its windows float on a workspace")
    case .open(let windows, let behind):
      must(now.mode == .scratchpad, "open: scratchpad mode")
      must(!windows.isEmpty, "open: has windows")
      must(Set(windows).count == windows.count, "open: no window twice")
      must(now.selected.map(windows.contains) == true, "open: one of its windows is selected")
      must(behind.isDisjoint(with: windows), "open: not also behind")
      for window in windows {
        must(now.layout(of: window, on: now.workspace) == "floating", "open: they float here")
        must(frames[window].map(now.area.contains) == true, "open: they are on screen")
      }
    }
  }
}

// MARK: Helpers

var name = ""
var count = 0
func fail(_ message: String) -> Never { print("FAILED \(name): \(message)"); exit(1) }
func expect(_ condition: Bool, _ message: String) { if !condition { fail(message) } }

/// Starts with window 1 on workspace 1, and 2 and 3, from other apps, waiting.
func test(_ title: String, _ steps: (inout FakeMac) -> Void) {
  name = title
  var mac = FakeMac()
  for id in 1...3 { mac.new(id, app: Int32(id)) }
  mac.send(2)
  mac.send(3)
  steps(&mac)
  mac.check(title)
  count += 1
}

extension FakeMac {
  var open: [Int] {
    if case .open(let windows, _) = pad.state { return windows.map(\.id) }
    return []
  }
  func isAt(_ id: Int, _ workspace: String, _ layout: String = "floating") -> Bool {
    now.windows.contains {
      $0.window.id == id && $0.workspace == workspace && $0.layout == layout
    }
  }
  func frame(_ id: Int) -> CGRect { frames.first { $0.key.id == id }?.value ?? .null }
}

// MARK: Opening

test("sending a window keeps you where you are") {
  expect($0.now.workspace == "1" && $0.now.selected?.id == 1 && $0.open.isEmpty, "stays")
}
test("Super + S opens it over the workspace") {
  $0.press(.scratchpad)
  expect($0.open == [2, 3] && $0.now.workspace == "1", "open")
}
test("Super + S with nothing waiting does nothing") {
  $0.close(2)
  $0.close(3)
  $0.press(.scratchpad)
  expect($0.now.mode == .main && $0.open.isEmpty, "closed")
}
test("an app key opens it with that app selected") {
  $0.key(.appKey(app: 3))
  expect($0.open == [2, 3] && $0.now.selected?.id == 3 && !$0.openedApp, "open")
}
test("the Dock opens it, however early it is noticed") {
  for early in [true, false] {
    $0.activate(3, early: early)
    expect($0.open.sorted() == [2, 3] && $0.now.selected?.id == 3, "open")
    $0.press(.main)
  }
}
test("opening never shows its own workspace, not even for a moment") {
  expect($0.pad.handle(.activated(app: 2), $0.now) == [.catchSelected(to: "1")], "Dock")
  expect($0.pad.handle(.activated(app: 1), $0.now) == [], "only for its own apps")
  let actions = $0.pad.handle(.appKey(app: 2), $0.now)
  let (move, select) = (actions.firstIndex(of: .move(2, to: "1")), actions.firstIndex(of: .select(2)))
  expect(move != nil && select != nil && move! < select!, "app key: moves it, then selects it")
  $0.now.mode = .main
  $0.pad = Scratchpad($0.now, leftOpen: [])
}
test("it opens over an empty workspace") {
  $0.go("7")
  $0.key(.appKey(app: 2))
  expect($0.now.workspace == "7" && $0.open == [2, 3], "open")
}
test("going to its workspace opens it over the current one") {
  $0.go(scratchpadWorkspace)
  expect($0.now.workspace == "1" && !$0.open.isEmpty, "open")
}
test("going to its workspace while it is empty goes back") {
  $0.close(2)
  $0.close(3)
  $0.go(scratchpadWorkspace)
  expect($0.now.workspace == "1", "back")
}
test("windows come back in the same places and the same one selected") {
  $0.press(.scratchpad)
  $0.click(3)
  $0.key(.swap(.left))
  let places = $0.frames
  $0.press(.main)
  $0.press(.scratchpad)
  expect($0.frames == places && $0.now.selected?.id == 3, "same")
}

// MARK: Closing

test("Super + S closes it") {
  $0.press(.scratchpad)
  $0.press(.main)
  expect($0.isAt(2, "S") && $0.isAt(3, "S") && $0.now.selected?.id == 1, "put away")
}
test("selecting a window behind closes it") {
  $0.press(.scratchpad)
  $0.click(1)
  expect($0.open.isEmpty && $0.now.selected?.id == 1, "closed")
}
test("another workspace closes it") {
  $0.press(.scratchpad)
  $0.go("5")
  expect($0.open.isEmpty && $0.now.workspace == "5" && $0.isAt(2, "S"), "closed")
}
test("the key of an app that is not in it closes it") {
  $0.press(.scratchpad)
  $0.key(.appKey(app: 1))
  expect($0.open.isEmpty && $0.openedApp, "closed")
}
test("the key of an app that is not running closes it") {
  $0.press(.scratchpad)
  $0.key(.appKey(app: nil))
  expect($0.open.isEmpty && $0.openedApp, "closed")
}
test("closing its last window closes it") {
  $0.press(.scratchpad)
  $0.close(2)
  expect($0.frame(3).width > 1200, "the other one gets the room")
  $0.close(3)
  expect($0.open.isEmpty, "closed")
}

// MARK: While it is open

test("arrow keys stay inside it") {
  $0.press(.scratchpad)
  $0.click(3)
  $0.key(.focus(.left))
  expect($0.now.selected?.id == 2 && !$0.open.isEmpty, "to the left")
  $0.key(.focus(.left))
  expect($0.now.selected?.id == 2 && !$0.open.isEmpty, "stays at the edge")
  $0.key(.focus(.right))
  expect($0.now.selected?.id == 3, "to the right")
}
test("windows swap places") {
  $0.press(.scratchpad)
  $0.click(3)
  let (a, b) = ($0.frame(2), $0.frame(3))
  $0.key(.swap(.left))
  expect($0.frame(3) == a && $0.frame(2) == b && $0.now.selected?.id == 3, "swapped")
}
test("Super + F fills the screen and goes back") {
  $0.press(.scratchpad)
  let before = $0.frame(2)
  $0.click(2)
  $0.key(.fill)
  expect($0.frame(2) == $0.now.area, "fills")
  $0.key(.fill)
  expect($0.frame(2) == before, "back")
  $0.key(.fill)
  $0.click(3)
  expect($0.frame(2) == before, "selecting another one ends it")
  $0.key(.fill)
  $0.press(.main)
  $0.press(.scratchpad)
  expect($0.frame(3) != $0.now.area, "closing ends it")
}
test("it grows, shrinks and turns") {
  $0.press(.scratchpad)
  let before = $0.frame(2)
  $0.key(.grow)
  expect($0.frame(2).width > before.width, "grows")
  for _ in 1...9 { $0.key(.grow) }
  for _ in 1...20 { $0.key(.shrink) }
  expect($0.frame(2).width > 300, "not too small")
  $0.key(.resetSize)
  expect($0.frame(2) == before, "normal")
  $0.key(.turn)
  expect($0.frame(2).width > $0.frame(2).height && $0.frame(3).minY > $0.frame(2).maxY, "stacked")
}
test("a new window from one of its apps joins it") {
  $0.press(.scratchpad)
  $0.new(4, app: 2)
  expect($0.open == [2, 3, 4] && $0.isAt(4, "1"), "joins")
  $0.press(.main)
  expect($0.isAt(4, "S"), "and leaves with it")
}
test("a new window from another app closes it") {
  $0.press(.scratchpad)
  $0.new(4, app: 4)
  expect($0.open.isEmpty && $0.isAt(4, "1", "h_tiles"), "closed")
}
test("a window sent back leaves the others open") {
  $0.press(.scratchpad)
  $0.click(3)
  $0.click(2)
  $0.click(3)
  $0.send(3)
  expect($0.open == [2] && $0.isAt(3, "S"), "one left")
}

// MARK: Taking out

test("a window is taken out here") {
  $0.press(.scratchpad)
  $0.click(3)
  $0.key(.take(to: nil))
  expect($0.isAt(3, "1", "h_tiles") && $0.isAt(2, "S") && $0.open.isEmpty, "taken")
}
test("a window is taken to another workspace") {
  $0.press(.scratchpad)
  $0.click(3)
  $0.key(.take(to: "7"))
  expect($0.isAt(3, "7", "h_tiles") && $0.now.workspace == "7" && $0.open.isEmpty, "taken")
  $0.key(.back)
  expect($0.now.workspace == "1", "back works after it")
}

// MARK: Workspaces and restarts

test("last and next workspace skip it") {
  $0.new(4, app: 4)
  $0.go("5")
  $0.new(5, app: 5)
  $0.key(.appKey(app: 2))
  $0.press(.main)
  $0.key(.back)
  expect($0.now.workspace == "1", "back")
  $0.key(.next)
  expect($0.now.workspace == "5", "next")
  $0.key(.next)
  expect($0.now.workspace == "1", "around")
}
test("an app with a window elsewhere goes to that one") {
  $0.new(4, app: 2)
  $0.key(.appKey(app: 2))
  expect($0.openedApp && $0.open.isEmpty, "not the scratchpad")
}
test("a restart while open keeps its windows together") {
  $0.press(.scratchpad)
  $0.pad = Scratchpad($0.now, leftOpen: [2, 3])
  $0.settle()
  expect($0.open == [2, 3], "still open")
  $0.press(.main)
  expect($0.isAt(2, "S") && $0.isAt(3, "S"), "put away")
}
test("an app is only deselected when it hides on an empty workspace") {
  $0.go("7")
  expect($0.now.activeApp == nil, "deselected")
}

// MARK: Anything, in any order

/// The same steps every time, so that a build never fails by chance. Pass another
/// number to try other steps.
struct Steps: RandomNumberGenerator {
  var state: UInt64
  mutating func next() -> UInt64 { // SplitMix64
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}
var random = Steps(state: CommandLine.arguments.dropFirst().first.flatMap { UInt64($0) } ?? 1)
var steps = 0
for round in 1...400 {
  name = "random round \(round)"
  var mac = FakeMac()
  var story: [String] = []
  var nextID = 1
  for _ in 1...60 {
    let ids = mac.now.windows.map(\.window.id)
    let id = ids.randomElement(using: &random) ?? 0
    let app = Int32.random(in: 1...4, using: &random)
    let workspace = ["1", "2", "3", scratchpadWorkspace].randomElement(using: &random)!
    let direction = [Direction.left, .right, .up, .down].randomElement(using: &random)!
    let choice = Int.random(in: 0...19, using: &random)
    story.append("\(choice)(\(id), app \(app), \(workspace), \(direction))")
    switch choice {
    case 0, 1: if ids.count < 7 { mac.new(nextID, app: app, floating: nextID % 5 == 0); nextID += 1 }
    case 2: mac.close(id)
    case 3, 4: mac.click(id)
    case 5: mac.go(workspace)
    case 6, 7, 8: mac.press(mac.now.mode == .main ? .scratchpad : .main)
    case 9, 10: if let selected = mac.now.selected { mac.send(selected.id) }
    case 11: mac.key(.appKey(app: ids.isEmpty ? nil : app))
    case 12: mac.activate(app, early: Bool.random(using: &random))
    case 13: mac.key(.take(to: workspace == scratchpadWorkspace ? nil : workspace))
    case 14: mac.key(.focus(direction))
    case 15: mac.key(.swap(direction))
    case 16: mac.key([.fill, .turn].randomElement(using: &random)!)
    case 17: mac.key([.grow, .shrink, .resetSize].randomElement(using: &random)!)
    case 18: mac.key([.back, .next].randomElement(using: &random)!)
    default: mac.pad = Scratchpad(mac.now, leftOpen: mac.open); mac.settle()
    }
    mac.check(story.joined(separator: ", "))
    steps += 1
  }
}
print("\(count) rules and \(steps) random steps passed")
