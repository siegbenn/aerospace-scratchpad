import Foundation

// Runs the rules against a stand-in for AeroSpace, see FakeMac.swift. First each rule by itself,
// then thousands of random steps, after which what must always be true is checked.
// `nix flake check` runs this.

// MARK: Helpers

var name = ""
var count = 0
func fail(_ message: String) -> Never { print("FAILED \(name): \(message)"); exit(1) }
func expect(_ condition: Bool, _ message: String) { if !condition { fail(message) } }

/// Starts with window 1 on workspace 1, and 2 and 3, from other apps, waiting.
func test(_ title: String, _ steps: (inout FakeMac) -> Void) {
  name = title
  var mac = FakeMac()
  mac.story = [title]
  for id in 1...3 { mac.new(id, app: Int32(id)) }
  mac.send(2)
  mac.send(3)
  steps(&mac)
  mac.check()
  count += 1
}

extension FakeMac {
  var open: [Int] {
    if case .open(let windows, _) = pad.state { return windows.map(\.id) }
    return []
  }
  func isAt(_ id: Int, _ workspace: String, tiled: Bool = false) -> Bool {
    now.windows.contains {
      $0.window.id == id && $0.workspace == workspace && $0.isFloating != tiled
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
test("Super + S with nothing waiting never changes the mode, which the menu bar shows") {
  $0.close(2)
  $0.close(3)
  var pad = $0.pad
  expect(pad.handle(.toggle, $0.now).isEmpty, "nothing at all")
}
test("each Super + S counts, however fast") {
  for i in 1...6 {
    $0.key(.toggle)
    expect($0.open.isEmpty == i.isMultiple(of: 2), "press \(i)")
  }
}
test("Super + S right after going to another workspace opens it there") {
  var pad = $0.pad
  var now = $0.now
  now.workspace = "2"
  now.selected = nil
  expect(pad.handle(.toggle, now).contains(.float(2, on: "2")), "there")
}
test("the scratchpad's mode opens it too, or goes away") {
  $0.enter(.scratchpad)
  expect($0.open == [2, 3], "open")
  $0.enter(.main)
  $0.close(2)
  $0.close(3)
  $0.enter(.scratchpad)
  expect($0.now.mode == .main, "back to main")
}
test("an app key opens it with that app selected") {
  $0.key(.appKey(app: 3, bundle: ""))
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
  let actions = $0.pad.handle(.appKey(app: 2, bundle: ""), $0.now)
  let move = actions.firstIndex(of: .float(2, on: "1"))
  let select = actions.firstIndex(of: .select(2))
  expect(move != nil && select != nil && move! < select!, "app key: moves it, then selects it")
  $0.restart()
}
test("it opens over an empty workspace") {
  $0.go("7")
  $0.key(.appKey(app: 2, bundle: ""))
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
  $0.drag(2, to: CGRect(x: 40, y: 60, width: 300, height: 700))
  $0.key(.swap(.left))
  let places = [$0.frame(2), $0.frame(3)]
  $0.press(.main)
  $0.press(.scratchpad)
  expect([$0.frame(2), $0.frame(3)] == places && $0.now.selected?.id == 3, "same")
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
  $0.key(.appKey(app: 1, bundle: ""))
  expect($0.open.isEmpty && $0.openedApp, "closed")
}
test("the key of an app that is not running closes it") {
  $0.press(.scratchpad)
  $0.key(.appKey(app: nil, bundle: ""))
  expect($0.open.isEmpty && $0.openedApp, "closed")
}
test("closing its last window closes it") {
  $0.press(.scratchpad)
  let before = $0.frame(3)
  $0.close(2)
  expect($0.frame(3) == before, "the other one stays as it is")
  $0.close(3)
  expect($0.open.isEmpty, "closed")
}

test("it does not open itself again when the same app is behind it") {
  $0.echoesAreEarly = true
  $0.hasEchoes = true
  $0.new(21, app: 2)
  $0.press(.scratchpad)
  $0.click(2)
  $0.click(3)
  $0.now.time += 9
  $0.press(.main)
  expect($0.open.isEmpty && $0.now.selected?.id == 21, "stays closed")
}
test("nor when that app was also selected in it") {
  $0.new(21, app: 2)
  $0.press(.scratchpad)
  $0.click(2)
  $0.now.time += 9
  $0.hasEchoes = true
  $0.press(.main)
  expect($0.open.isEmpty && $0.now.selected?.id == 21, "stays closed")
}
test("nor when you go to a workspace with that app") {
  $0.new(21, app: 2)
  $0.go("5")
  $0.new(4, app: 4)
  $0.press(.scratchpad)
  $0.click(2)
  $0.click(4)
  $0.now.time += 9
  $0.hasEchoes = true
  $0.go("1")
  expect($0.open.isEmpty && $0.now.selected?.id == 21, "stays closed")
}
test("it goes back to your window, not to one that opened behind it") {
  $0.click(2)
  $0.click(1)
  $0.now.time += 9
  $0.hasEchoes = true
  $0.add(21, app: 2)
  $0.add(22, app: 2, inBackground: true)
  $0.settle()
  expect($0.open.isEmpty && $0.now.selected?.id == 21, "yours")
}
test("Super + S opens it, even while macOS reports the wrong window") {
  $0.new(21, app: 2)
  var now = $0.now
  now.workspace = scratchpadWorkspace
  now.selected = now.windows.first { $0.window.id == 2 }?.window
  now.mode = .scratchpad
  var pad = $0.pad
  expect(pad.handle(.changed, now).contains(.select(2)), "opens")
}
test("an app with a window outside goes there, on any workspace") {
  $0.new(21, app: 2)
  $0.go("3")
  $0.new(4, app: 4)
  $0.activate(2)
  expect($0.open.isEmpty && $0.now.selected?.id == 21, "the Dock")
  $0.click(4)
  $0.click(2)
  expect($0.open.isEmpty && $0.now.selected?.id == 21, "its other window")
  $0.press(.scratchpad)
  expect($0.open.contains(2), "but Super + S opens it")
}

// MARK: While it is open

test("Super + 1 closes it on workspace 1 too") {
  $0.press(.scratchpad)
  $0.goKey("1")
  expect($0.open.isEmpty && $0.now.workspace == "1" && $0.now.selected?.id == 1, "closed")
}
test("the next workspace closes it, also if there is no other") {
  $0.press(.scratchpad)
  $0.key(.next)
  expect($0.open.isEmpty && $0.now.workspace == "1", "closed")
}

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
test("windows swap places, and keep their sizes") {
  $0.press(.scratchpad)
  $0.drag(2, to: CGRect(x: 100, y: 200, width: 300, height: 400))
  $0.drag(3, to: CGRect(x: 800, y: 300, width: 500, height: 300))
  $0.click(3)
  $0.key(.swap(.left))
  expect($0.frame(3) == CGRect(x: 0, y: 250, width: 500, height: 300), "\($0.frame(3))")
  expect($0.frame(2) == CGRect(x: 900, y: 250, width: 300, height: 400), "\($0.frame(2))")
  expect($0.now.selected?.id == 3, "the same one selected")
}
test("windows stay where you put them, at the size you gave them") {
  let (a, b) = (CGRect(x: 30, y: 50, width: 333, height: 777), CGRect(x: 200, y: 90, width: 801, height: 402))
  $0.press(.scratchpad)
  $0.drag(2, to: a)
  $0.drag(3, to: b)
  func same(_ mac: FakeMac, _ when: String) { expect(mac.frame(2) == a && mac.frame(3) == b, when) }
  $0.press(.main)
  $0.press(.scratchpad)
  same($0, "closed and opened")
  $0.click(2)
  $0.click(3)
  same($0, "selected")
  $0.new(4, app: 2)
  same($0, "another one joins")
  $0.close(4)
  same($0, "and goes")
  $0.goKey("5")
  $0.press(.scratchpad)
  same($0, "on another workspace")
  $0.press(.main)
  $0.restart()
  $0.press(.scratchpad)
  same($0, "after a restart")
  $0.lock([1, 3, 2])
  $0.press(.main)
  $0.press(.scratchpad)
  same($0, "after a wake")
}
test("one moved just before it closes stays there too") {
  $0.press(.scratchpad)
  let window = $0.now.windows.first { $0.window.id == 2 }!.window
  let place = CGRect(x: 10, y: 50, width: 400, height: 300)
  $0.frames[window] = place // the program has not noticed yet
  $0.key(.toggle)
  $0.press(.scratchpad)
  expect($0.frame(2) == place, "there")
}
test("also when another app's window closes it at that moment") {
  $0.press(.scratchpad)
  $0.late = (4, 4)
  let place = CGRect(x: 10, y: 50, width: 400, height: 300)
  $0.drag(2, to: place)
  expect($0.open.isEmpty, "closed")
  $0.press(.scratchpad)
  expect($0.frame(2) == place, "there")
}
test("a window comes in at its own size, and not exactly over another") {
  $0.press(.scratchpad)
  expect($0.frame(2).size == CGSize(width: 600, height: 400) && $0.frame(3).size == $0.frame(2).size, "its size")
  expect($0.frame(2).origin != $0.frame(3).origin, "both can be seen")
}
test("a window that joins stays where its app opened it") {
  $0.press(.scratchpad)
  $0.new(4, app: 2)
  expect($0.frame(4) == CGRect(x: 100, y: 100, width: 600, height: 400), "there")
}
test("windows that cover each other keep their order") {
  $0.press(.scratchpad)
  $0.new(4, app: 2)
  for id in [3, 4, 2] { $0.click(id) }
  $0.press(.main)
  $0.press(.scratchpad)
  expect($0.inFront == [3, 4, 2], "\($0.inFront)")
}
test("a window from a larger screen comes back in reach") {
  $0.press(.scratchpad)
  $0.drag(2, to: CGRect(x: 1000, y: 100, width: 400, height: 300))
  $0.press(.main)
  $0.now.area = CGRect(x: 0, y: 33, width: 900, height: 600)
  $0.press(.scratchpad)
  expect($0.frame(2) == CGRect(x: 250, y: 183, width: 400, height: 300), "in the middle, \($0.frame(2))")
  $0.now.area = CGRect(x: 0, y: 33, width: 1512, height: 949)
  $0.drag(2, to: $0.frame(2)) // the one time that it is not where you put it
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
test("moving a window that fills the screen ends that, and it stays there") {
  $0.press(.scratchpad)
  $0.key(.fill)
  let place = CGRect(x: 10, y: 50, width: 400, height: 300)
  $0.drag($0.now.selected!.id, to: place)
  $0.press(.main)
  $0.press(.scratchpad)
  expect($0.frame($0.now.selected!.id) == place, "there")
}
test("only the selected window grows and shrinks") {
  $0.press(.scratchpad)
  $0.click(2)
  let other = $0.frame(3)
  let before = $0.frame(2)
  $0.key(.grow)
  expect($0.frame(2).width > before.width, "grows")
  for _ in 1...9 { $0.key(.grow) }
  for _ in 1...20 { $0.key(.shrink) }
  expect($0.frame(2).width > 300, "not too small")
  $0.key(.resetSize)
  expect($0.frame(2).width == 1270, "normal")
  expect($0.frame(3) == other, "the other one stays")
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
  expect($0.open.isEmpty && $0.isAt(4, "1", tiled: true), "closed")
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
  expect($0.isAt(3, "1", tiled: true) && $0.isAt(2, "S") && $0.open.isEmpty, "taken")
}
test("a window is taken to another workspace") {
  $0.press(.scratchpad)
  $0.click(3)
  $0.key(.take(to: "7"))
  expect($0.isAt(3, "7", tiled: true) && $0.now.workspace == "7" && $0.open.isEmpty, "taken")
  $0.key(.back)
  expect($0.now.workspace == "1", "back works after it")
}

// MARK: Workspaces and restarts

test("last and next workspace skip it") {
  $0.new(4, app: 4)
  $0.go("5")
  $0.new(5, app: 7)
  $0.key(.appKey(app: 2, bundle: ""))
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
  $0.key(.appKey(app: 2, bundle: ""))
  expect($0.openedApp && $0.open.isEmpty, "not the scratchpad")
}
test("a restart while open keeps its windows together") {
  $0.press(.scratchpad)
  $0.restart()
  expect($0.open == [2, 3], "still open")
  $0.press(.main)
  expect($0.isAt(2, "S") && $0.isAt(3, "S"), "put away")
}
test("an app is only deselected when it hides on an empty workspace") {
  $0.go("7")
  expect($0.now.activeApp == nil, "deselected")
}

// MARK: Where apps start

test("an app starts on its workspace, and takes you there") {
  $0.new(5, app: 5)
  expect($0.isAt(5, "2", tiled: true) && $0.now.workspace == "2" && $0.now.selected?.id == 5, "there")
  $0.key(.back)
  expect($0.now.workspace == "1", "back returns to where you were")
}
test("a settled app's new windows open where you are") {
  $0.new(5, app: 5)
  $0.go("1")
  $0.now.time += AppStarts.duration
  $0.new(50, app: 5)
  expect($0.isAt(50, "1", tiled: true) && $0.now.workspace == "1", "the second one stays")
}
test("a window you moved stays, until the app starts again") {
  $0.new(5, app: 5)
  $0.send(5)
  $0.press(.scratchpad)
  $0.press(.main)
  expect($0.isAt(5, "S"), "stays in the scratchpad")
  $0.close(5)
  $0.go("3")
  $0.new(50, app: 5)
  expect($0.isAt(50, "2", tiled: true), "starts there again")
}
test("starting one closes the scratchpad") {
  $0.press(.scratchpad)
  $0.new(5, app: 5)
  expect($0.open.isEmpty && $0.isAt(2, "S") && $0.now.workspace == "2", "closed")
}
test("an app can start in the scratchpad") {
  for _ in 1...2 { // closed, then open
    $0.new(6, app: 6)
    expect($0.open.contains(6) && $0.now.selected?.id == 6 && $0.now.workspace == "1", "open")
    $0.close(6)
    if $0.open.isEmpty { $0.press(.scratchpad) }
  }
}
test("one that opens in the background does not take you along") {
  $0.new(5, app: 5, inBackground: true)
  expect($0.isAt(5, "2", tiled: true) && $0.now.workspace == "1", "2")
  $0.new(6, app: 6, inBackground: true)
  expect($0.isAt(6, "S") && $0.open.isEmpty, "the scratchpad")
}
test("a dialog that comes first still floats") {
  $0.new(5, app: 5, floating: true)
  expect($0.isAt(5, "2") && $0.now.workspace == "2", "floats")
}
test("an app key goes to the workspace before it opens the app") {
  let actions = $0.pad.handle(.appKey(app: nil, bundle: "app5"), $0.now)
  expect(actions == [.show(workspace: "2"), .openApp], "first there")
}
test("a restart moves nothing") {
  $0.new(5, app: 5)
  $0.moveTo("1")
  $0.restart()
  expect($0.isAt(5, "1", tiled: true), "stays")
}
test("windows that open together all go there") {
  $0.new([51, 52, 53], app: 5)
  for id in [51, 52, 53] { expect($0.isAt(id, "2", tiled: true), "all three") }
  expect($0.now.workspace == "2" && $0.now.selected?.id == 53, "with the last one selected")
}
test("also one that appears while another is on its way") {
  $0.late = (52, 5)
  $0.new(51, app: 5)
  expect($0.isAt(51, "2", tiled: true) && $0.isAt(52, "2", tiled: true), "both")
}
test("also one that appears a moment later, when you have left") {
  $0.new(51, app: 5)
  $0.go("1")
  $0.now.time += 1
  $0.new(52, app: 5)
  expect($0.isAt(52, "2", tiled: true), "still starting")
  $0.go("1")
  $0.now.time += AppStarts.duration
  $0.new(53, app: 5)
  expect($0.isAt(53, "1", tiled: true), "settled")
}
test("two apps can start at once") {
  $0.now.time += 9
  $0.add(51, app: 5)
  $0.add(61, app: 6)
  $0.settle()
  expect($0.isAt(51, "2", tiled: true) && $0.open.contains(61), "each to its own")
}
test("two new windows both join the scratchpad") {
  $0.press(.scratchpad)
  $0.new([41, 42], app: 2)
  expect($0.open == [2, 3, 41, 42], "both")
}
test("a starting app's window stays behind the scratchpad, not in it") {
  $0.go("2")
  $0.new(51, app: 5)
  $0.send(51)
  $0.press(.scratchpad)
  $0.new(52, app: 5, inBackground: true)
  expect($0.isAt(52, "2", tiled: true) && !$0.open.contains(52), "behind")
}
test("a starting app's window does not join the scratchpad on its way") {
  $0.new(51, app: 5)
  $0.send(51)
  $0.go("1")
  $0.press(.scratchpad)
  $0.click(2)
  $0.new(52, app: 5, inBackground: true)
  expect($0.isAt(52, "2", tiled: true) && $0.open.contains(51), "goes to its workspace")
}
test("a window that joins just as the scratchpad closes goes with it") {
  $0.press(.scratchpad)
  $0.add(4, app: 2, inBackground: true)
  $0.click(1)
  expect($0.isAt(4, "S") && $0.open.isEmpty, "put away")
}
test("a moved window splits the last one used") {
  $0.go("2")
  for id in 11...13 { $0.new(id, app: 1) }
  $0.go("1")
  $0.new([51, 52], app: 5, inBackground: true)
  expect($0.tree("2") == "h[11 v[12 h[13 v[51 52]]]]", $0.tree("2"))
}

// MARK: Floating windows

test("Super + ` goes through the floating windows, and back") {
  $0.new(11, app: 1)
  $0.new([12, 13], app: 2, floating: true)
  $0.click(11)
  $0.key(.floating)
  expect($0.now.selected?.id == 12 && Set($0.raised) == [12, 13], "all in front, the first selected")
  expect($0.raised.last == 12, "the selected one on top")
  $0.key(.floating)
  expect($0.now.selected?.id == 13, "the next one")
  $0.key(.floating)
  expect($0.now.selected?.id == 11, "back to the window you were in")
  expect($0.isAt(12, "1") && $0.isAt(13, "1") && $0.isAt(11, "1", tiled: true), "nothing moves")
}
test("Super + ` only sees this workspace") {
  $0.new(11, app: 1, floating: true)
  $0.go("2")
  $0.new(12, app: 2)
  $0.key(.floating)
  expect($0.now.selected?.id == 12 && $0.now.workspace == "2", "nothing floats here")
}
test("Super + ` starts over where nothing is tiled") {
  $0.go("2")
  $0.new([11, 12], app: 1, floating: true)
  $0.click(12)
  $0.key(.floating)
  expect($0.now.selected?.id == 11, "the first one again")
}
test("Super + ` goes through the scratchpad's windows while it is open") {
  $0.new(11, app: 1, floating: true)
  $0.press(.scratchpad)
  let first = $0.now.selected?.id
  $0.key(.floating)
  expect($0.now.selected?.id != first && $0.open == [2, 3], "the other one")
  $0.key(.floating)
  expect($0.now.selected?.id == first && $0.open == [2, 3], "and the first again")
}

// MARK: Hidden windows

/// Finds them on workspace 1. `windows` has the front one first, which is selected.
func hidden(
  _ windows: [(id: Int, frame: CGRect)], layouts: [Int: String] = [:], scratchpad: [Int] = [],
  app: (Int) -> Int32 = { Int32($0) }
) -> [Int] {
  let area = CGRect(x: 0, y: 0, width: 1000, height: 1000)
  var now = Desktop(area: area)
  now.windows = windows.map {
    .init(window: Window(id: $0.id, native: $0.id, app: app($0.id)), workspace: "1", layout: layouts[$0.id] ?? "floating")
  }
  var finder = HiddenWindows()
  return finder.find(
    now, scratchpad: now.windows.map(\.window).filter { scratchpad.contains($0.id) },
    on: windows.map { OnScreen(native: $0.id, frame: $0.frame) }, isMinimized: { _ in false }
  ).map(\.id)
}
let full = CGRect(x: 0, y: 0, width: 1000, height: 1000)
let left = CGRect(x: 0, y: 0, width: 500, height: 1000)
let right = CGRect(x: 500, y: 0, width: 500, height: 1000)
let small = CGRect(x: 400, y: 400, width: 200, height: 200)

test("a covered window is hidden, and one in front is not") { _ in
  expect(hidden([(1, full), (2, small)]) == [2], "covered")
  expect(hidden([(2, small), (1, full)]) == [], "in front")
  expect(hidden([(1, left), (2, right)]) == [], "side by side")
}
test("two windows can cover one together") { _ in
  expect(hidden([(1, left), (2, right), (3, small)]) == [3], "covered by both")
  expect(hidden([(1, left), (3, small)]) == [], "half of it can be seen")
  expect(hidden([(1, left), (2, left), (3, full)]) == [2], "the same part covered twice counts once")
}
test("a window that is mostly covered is hidden") { _ in
  let most = CGRect(x: 0, y: 0, width: 760, height: 1000)
  let less = CGRect(x: 0, y: 0, width: 740, height: 1000)
  expect(hidden([(1, most), (2, full)]) == [2], "24% left")
  expect(hidden([(1, less), (2, full)]) == [], "26% left")
}
test("a window off the screen is hidden") { _ in
  expect(hidden([(1, small), (2, full.offsetBy(dx: 999, dy: 0))]) == [2], "in the corner")
}
test("the open scratchpad hides nothing") { _ in
  expect(hidden([(1, full), (2, full)], scratchpad: [1]) == [], "the one behind it")
  expect(hidden([(1, full), (2, full), (3, small)], scratchpad: [1]) == [3], "but others still can")
}
test("hidden apps count, macOS's own full screen does not") { _ in
  expect(hidden([(1, small), (2, small)], layouts: [1: "macos_native_window_of_hidden_app"]) == [1], "Command + H")
  expect(hidden([(1, small), (2, left)], layouts: [2: "macos_native_fullscreen"]) == [], "full screen")
}
test("each app counts once") { _ in
  expect(hidden([(1, full), (2, small), (3, small), (4, small)], app: { $0 == 4 ? 4 : 2 }) == [4, 2].sorted(), "one each")
}
test("minimized windows are remembered where they were, closed ones are not") {
  var finder = HiddenWindows()
  let screen = { (now: Desktop) in now.windows.map { OnScreen(native: $0.window.native, frame: now.area) } }
  func find(_ mac: FakeMac, minimized: Int?) -> [Int] {
    finder.find(mac.now, scratchpad: [], on: screen(mac.now).prefix(1).map { $0 }) { $0.id == minimized }.map(\.id)
  }
  $0.new(11, app: 11)
  _ = find($0, minimized: nil)
  $0.close(11) // AeroSpace stops listing it either way
  expect(find($0, minimized: 11) == [11], "minimized")
  expect(find($0, minimized: 11) == [11], "still")
  $0.go("2")
  expect(find($0, minimized: 11) == [], "not on another workspace")
  $0.go("1")
  expect(find($0, minimized: 11) == [11], "back on its own")
  expect(find($0, minimized: nil) == [], "closed")
  expect(find($0, minimized: 11) == [], "and then forgotten")
}
test("it waits until macOS shows what AeroSpace reports") {
  $0.new(11, app: 1)
  let area = $0.now.area
  let (old, new) = (OnScreen(native: 1001, frame: area), OnScreen(native: 1011, frame: area))
  expect($0.now.selected?.id == 11, "selected")
  expect(!HiddenWindows.isSettled($0.now, on: [old, new]), "not in front yet")
  expect(!HiddenWindows.isSettled($0.now, on: [new]), "one is missing")
  let away = OnScreen(native: 1001, frame: area.offsetBy(dx: 1511, dy: 948))
  expect(!HiddenWindows.isSettled($0.now, on: [new, away]), "still in the corner")
  expect(HiddenWindows.isSettled($0.now, on: [new, old]), "all there")
}
test("clicking an icon brings that window to the front") {
  $0.new([11, 12], app: 4, floating: true)
  $0.click(1)
  $0.key(.reveal($0.now.windows.first { $0.window.id == 11 }!.window))
  expect($0.now.selected?.id == 11 && $0.raised == [11], "in front and selected")
  $0.key(.reveal(Window(id: 99, native: 99, app: 9)))
  expect($0.unminimized == 99, "one that AeroSpace does not list is minimized")
}
test("clicking an icon closes the scratchpad") {
  $0.new(11, app: 4, floating: true)
  $0.press(.scratchpad)
  let window = $0.now.windows.first { $0.window.id == 11 }!.window
  var pad = $0.pad
  expect(pad.handle(.reveal(window), $0.now).contains(.mode(.main)), "at once, not afterwards")
  $0.key(.reveal(window))
  expect($0.open.isEmpty && $0.now.selected?.id == 11 && $0.now.mode == .main, "closed")
}

test("a click only counts if it changed a managed window") {
  let area = $0.now.area
  let (one, two) = (OnScreen(native: 1001, frame: area), OnScreen(native: 1002, frame: area))
  let menu = OnScreen(native: 9999, frame: area)
  let now = $0.now
  let managed = { HiddenWindows.managed(now, on: $0) }
  let before = managed([one, two])
  expect(before == [one, two], "both are managed")
  expect(managed([menu, one, two]) == before, "a menu changes nothing")
  expect(managed([two, one]) != before, "another one is in front")
  expect(managed([one]) != before, "one was minimized")
  let moved = OnScreen(native: 1002, frame: area.offsetBy(dx: 5, dy: 0))
  let resized = OnScreen(native: 1002, frame: area.insetBy(dx: 5, dy: 0))
  expect(managed([one, moved]) != before, "one was moved")
  expect(managed([one, resized]) != before, "one was resized")
}

// MARK: Locking the screen

test("a wake leaves windows where you moved them") {
  $0.new(5, app: 5)
  $0.go("3")
  $0.new(6, app: 6)
  $0.press(.main)
  $0.click(5)
  $0.moveTo("3")
  $0.lock([5, 6, 1, 2, 3])
  expect($0.isAt(5, "3", tiled: true), "not back to where its app starts")
}
test("a wake leaves the scratchpad open") {
  $0.press(.scratchpad)
  $0.lock([1, 3, 2])
  expect($0.open == [2, 3], "with the same windows")
  $0.press(.main)
  expect($0.isAt(2, "S") && $0.isAt(3, "S"), "and it still closes")
}
test("its keys work again if a window never comes back") {
  $0.press(.scratchpad)
  $0.appQuitsWhileLocked(2)
  $0.press(.main)
  expect($0.open.isEmpty && $0.isAt(3, "S"), "Super + S closes it")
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
  mac.hasEchoes = round.isMultiple(of: 2)
  mac.echoesAreEarly = round.isMultiple(of: 4)
  var nextID = 1
  for _ in 1...60 {
    let ids = mac.now.windows.map(\.window.id)
    let id = ids.randomElement(using: &random) ?? 0
    let app = Int32.random(in: 1...6, using: &random)
    let workspace = ["1", "2", "3", scratchpadWorkspace].randomElement(using: &random)!
    let direction = [Direction.left, .right, .up, .down].randomElement(using: &random)!
    let choice = Int.random(in: 0...24, using: &random)
    mac.story.append("\(choice)(\(id), app \(app), \(workspace), \(direction))")
    mac.now.time += [0, 0.05, 1, 4].randomElement(using: &random)!
    if ids.count < 8, choice.isMultiple(of: 4) {
      mac.late = (nextID, app)
      nextID += 1
    }
    switch choice {
    case 0, 1, 2:
      guard ids.count < 8 else { break }
      let count = Int.random(in: 1...3, using: &random)
      let floats = Int.random(in: 0...5, using: &random) == 0
      mac.new(
        Array(nextID..<nextID + count), app: app, floating: floats,
        inBackground: Int.random(in: 0...4, using: &random) == 0)
      nextID += count
    case 3: mac.close(id)
    case 4: mac.click(id)
    case 5:
      let isAlone = mac.late == nil
      guard workspace != scratchpadWorkspace, Bool.random(using: &random) else {
        mac.go(workspace)
        break
      }
      mac.goKey(workspace)
      if isAlone { expect(mac.open.isEmpty && mac.now.workspace == workspace, "goes there") }
    case 6, 7, 8: mac.press(mac.now.mode == .main ? .scratchpad : .main)
    case 9, 10: if let selected = mac.now.selected { mac.send(selected.id) }
    case 11: mac.key(.appKey(app: ids.isEmpty ? nil : app, bundle: "app\(app)"))
    case 12: mac.activate(app, early: Bool.random(using: &random))
    case 13: mac.key(.take(to: workspace == scratchpadWorkspace ? nil : workspace))
    case 14: mac.key(.focus(direction))
    case 15: mac.key(.swap(direction))
    case 16: mac.key(.fill)
    case 17: mac.key([.grow, .shrink, .resetSize].randomElement(using: &random)!)
    case 18: mac.key([.back, .next].randomElement(using: &random)!)
    case 19:
      if mac.now.mode == .main, workspace != scratchpadWorkspace { mac.moveTo(workspace) }
    case 20: mac.restart()
    case 24:
      guard let own = mac.open.randomElement(using: &random) else { break }
      mac.drag(own, to: CGRect(
        x: Int.random(in: 0...1400, using: &random), y: Int.random(in: 33...900, using: &random),
        width: Int.random(in: 100...1500, using: &random), height: Int.random(in: 80...900, using: &random)))
    case 21:
      let isAlone = mac.late == nil
      let before = mac.now
      mac.key(.floating)
      if isAlone { expect(mac.now.workspace == before.workspace && mac.now.mode == before.mode, "Super + ` stays here") }
    case 22:
      guard let hidden = mac.now.windows.first(where: { $0.window.id == id && $0.workspace == mac.now.workspace })
      else { break }
      let isAlone = mac.late == nil
      let wasOpen = mac.open.contains(id)
      mac.key(.reveal(hidden.window))
      if isAlone, !wasOpen { expect(mac.now.selected?.id == id && mac.open.isEmpty, "it is selected") }
    default:
      // Not while one is about to appear, as that one is not from before. And a lone
      // window that goes away may as well have been closed.
      if mac.late == nil, ids.count > 1 { mac.lock([1, 2, 3, 4, 5, 6].shuffled(using: &random)) }
    }
    mac.check()
    steps += 1
  }
}
print("\(count) rules and \(steps) random steps passed")
