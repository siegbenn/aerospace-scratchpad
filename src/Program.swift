import AppKit

/// Carries out what the rules decide.
final class Program {
  private let aerospace: AeroSpace
  private let split: String // AeroSpace commands that split a newly tiled window
  private let queue: DispatchQueue // which everything here runs on
  private let showHidden: ([Window]) -> Void
  private var now: Desktop
  private var pad: Scratchpad
  /// Whether nothing has happened since the last look. Then a key does not wait for
  /// another one, which takes AeroSpace a while.
  private var isFresh = false
  /// The managed windows as macOS showed them at the last settled look.
  private var lastScreen: [OnScreen] = []
  /// Whether only a click is being checked, so that `lastScreen` still holds.
  private var isChecking = false
  private var hidden = HiddenWindows()
  private var nextRefresh: DispatchWorkItem?

  init(
    _ aerospace: AeroSpace, split: String, homes: [String: String], on queue: DispatchQueue,
    showHidden: @escaping ([Window]) -> Void
  ) {
    self.aerospace = aerospace
    self.split = split
    self.queue = queue
    self.showHidden = showHidden
    now = aerospace.look()
    pad = Scratchpad(
      now, leftOpen: UserDefaults.standard.array(forKey: "open") as? [Int] ?? [],
      filled: UserDefaults.standard.object(forKey: "filled") as? Int,
      frames: savedFrames(), homes: homes)
    handle(.changed)
  }

  /// `app` is for the keys that open one.
  func handle(_ event: Event, app: URL? = nil) {
    switch event {
    case .activated, .caught: now.frames = [:] // no time to look first
    case .changed: now = withFrames(aerospace.look())
    default: now = withFrames(isFresh ? now.refreshed() : aerospace.look())
    }
    let actions = pad.handle(event, now)

    var arrangement: Arrangement?
    for case .place(let placements, let behind) in actions {
      arrangement = Arrangement(placements, above: behind)
    }
    var answer: [String] = []
    for request in requests(for: actions, split: split) {
      answer = aerospace.run(request)
    }
    for action in actions {
      switch action {
      case .catchSelected:
        if let id = answer.first.flatMap({ Int($0) }) { handle(.caught(id: id)) }
      case .place(let placements, _):
        arrangement?.finish()
        UserDefaults.standard.set(placements.map(\.window.id), forKey: "open")
        save(pad.layout)
      case .raise(let windows, let behind): raise(windows, above: behind)
      case .unminimize(let window): unminimize(window)
      case .openApp:
        if let app { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
      case .deselectApp:
        // This program has no windows, so nothing is selected while it is active.
        DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) }
      default: break
      }
    }
    refresh()
  }

  /// Adds the frames that the rules need.
  private func withFrames(_ now: Desktop) -> Desktop {
    var now = now
    for window in pad.unread(now) { now.frames[window] = frame(of: window) }
    return now
  }

  /// Notices where you put the scratchpad's windows, and finds the hidden windows. Once
  /// things are quiet, so that it never holds up a key.
  /// Looks again while macOS is still catching up, but not forever.
  func refresh(attempt: Int = 0) {
    schedule(after: HiddenWindows.waits[attempt]) { [self] in look(attempt: attempt) }
  }

  /// The mouse button was released. Most clicks change nothing here, and macOS can tell
  /// without AeroSpace. Selecting a window is an event of its own.
  func clicked() {
    // Otherwise there is nothing to compare with.
    guard isFresh || isChecking else { return refresh() }
    schedule(after: HiddenWindows.waits[0]) { [self] in
      isChecking = false
      if HiddenWindows.managed(now, on: windowsOnScreen()) == lastScreen {
        isFresh = true
      } else {
        look(attempt: 0)
      }
    }
    isChecking = true
  }

  private func schedule(after wait: TimeInterval, _ block: @escaping () -> Void) {
    nextRefresh?.cancel()
    isFresh = false
    isChecking = false
    let work = DispatchWorkItem(block: block)
    nextRefresh = work
    queue.asyncAfter(deadline: .now() + wait, execute: work)
  }

  private func look(attempt: Int) {
    now = aerospace.look()
    let screen = windowsOnScreen()
    if HiddenWindows.isSettled(now, on: screen) {
      noticeFrames()
      lastScreen = HiddenWindows.managed(now, on: screen)
      isFresh = true
    } else if attempt + 1 < HiddenWindows.waits.count {
      return refresh(attempt: attempt + 1)
    }
    var scratchpad: [Window] = []
    if case .open(let windows, _) = pad.state { scratchpad = windows }
    showHidden(
      hidden.find(now, scratchpad: scratchpad, on: screen, isMinimized: isMinimized))
  }

  private func noticeFrames() {
    let before = pad.layout.frames
    _ = pad.handle(.quiet, withFrames(now))
    if pad.layout.frames != before { save(pad.layout) }
  }

  func pressed(appKey name: String) {
    guard let path = NSWorkspace.shared.fullPath(forApplication: name) else {
      return report("There is no app called \(name).")
    }
    let url = URL(fileURLWithPath: path).standardizedFileURL
    let running = NSWorkspace.shared.runningApplications.first {
      $0.bundleURL?.standardizedFileURL == url
    }
    let bundle = Bundle(url: url)?.bundleIdentifier ?? ""
    handle(.appKey(app: running?.processIdentifier, bundle: bundle), app: url)
  }
}

// So that a restart does not lose where the windows were.

private func save(_ layout: Layout) {
  UserDefaults.standard.set(layout.filled?.id, forKey: "filled")
  let texts = layout.frames.map { ("\($0.id) \($0.native) \($0.app)", NSStringFromRect($1)) }
  UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: texts), forKey: "frames")
}

private func savedFrames() -> [Window: CGRect] {
  let texts = UserDefaults.standard.dictionary(forKey: "frames") as? [String: String] ?? [:]
  return Dictionary(uniqueKeysWithValues: texts.compactMap { key, frame in
    let words = key.split(separator: " ").compactMap { Int($0) }
    guard words.count == 3 else { return nil }
    return (Window(id: words[0], native: words[1], app: Int32(words[2])), NSRectFromString(frame))
  })
}

extension Event {
  /// From the arguments of a key.
  init?(_ words: [String]) {
    let direction = words.count > 1 ? Direction(rawValue: words[1]) : nil
    switch words.first {
    case "toggle": self = .toggle
    case "take": self = .take(to: words.count > 1 ? words[1] : nil)
    case "back": self = .back
    case "next": self = .next
    case "floating": self = .floating
    case "fill": self = .fill
    case "grow": self = .grow
    case "shrink": self = .shrink
    case "reset-size": self = .resetSize
    case "focus": if let direction { self = .focus(direction) } else { return nil }
    case "swap": if let direction { self = .swap(direction) } else { return nil }
    default: return nil
    }
  }
}
