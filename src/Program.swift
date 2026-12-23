import AppKit

/// Carries out what the rules decide.
final class Program {
  private let aerospace: AeroSpace
  private let split: String // AeroSpace commands that split a newly tiled window
  private let queue: DispatchQueue // which everything here runs on
  private let showHidden: ([Window]) -> Void
  private var now: Desktop
  private var pad: Scratchpad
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
      now, leftOpen: UserDefaults.standard.array(forKey: "open") as? [Int] ?? [], homes: homes)
    handle(.changed)
  }

  /// `app` is for the keys that open one.
  func handle(_ event: Event, app: URL? = nil) {
    switch event {
    case .activated, .caught: break // no time to look first
    default: now = aerospace.look()
    }
    let actions = pad.handle(event, now)

    var answer: [String] = []
    for request in requests(for: actions, split: split) {
      answer = aerospace.run(request)
    }
    for action in actions {
      switch action {
      case .catchSelected:
        if let id = answer.first.flatMap({ Int($0) }) { handle(.caught(id: id)) }
      case .place(let placements, let behind):
        place(placements, above: behind)
        UserDefaults.standard.set(placements.map(\.window.id), forKey: "open")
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
    refreshHidden()
  }

  /// Finds the hidden windows once things are quiet, so that it never holds up a key.
  /// Looks again while macOS is still catching up, but not forever.
  func refreshHidden(tries: Int = 10) {
    nextRefresh?.cancel()
    let refresh = DispatchWorkItem { [self] in
      let now = aerospace.look()
      let screen = windowsOnScreen()
      if tries > 1, !HiddenWindows.isSettled(now, on: screen) {
        return refreshHidden(tries: tries - 1)
      }
      var scratchpad: [Window] = []
      if case .open(let windows, _) = pad.state { scratchpad = windows }
      showHidden(
        hidden.find(now, scratchpad: scratchpad, on: screen, isMinimized: isMinimized))
    }
    nextRefresh = refresh
    queue.asyncAfter(deadline: .now() + 0.05, execute: refresh)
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
    case "turn": self = .turn
    case "focus": if let direction { self = .focus(direction) } else { return nil }
    case "swap": if let direction { self = .swap(direction) } else { return nil }
    default: return nil
    }
  }
}
