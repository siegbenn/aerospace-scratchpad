import AppKit

/// Carries out what the rules decide.
final class Program {
  private let aerospace: AeroSpace
  private let split: String // AeroSpace commands that split a newly tiled window
  private var now: Desktop
  private var pad: Scratchpad

  init(_ aerospace: AeroSpace, split: String) {
    self.aerospace = aerospace
    self.split = split
    now = aerospace.look()
    pad = Scratchpad(now, leftOpen: UserDefaults.standard.array(forKey: "open") as? [Int] ?? [])
    handle(.changed)
  }

  /// `app` is for the keys that open one.
  func handle(_ event: Event, app: URL? = nil) {
    switch event {
    case .activated, .caught: break // no time to look first
    default: now = aerospace.look()
    }
    let actions = pad.handle(event, now)

    // Together, so that nothing is drawn in between.
    let commands = actions.flatMap(command)
    let answer = commands.isEmpty ? [] : aerospace.run(commands)
    for action in actions {
      switch action {
      case .catchSelected:
        if let id = answer.first.flatMap({ Int($0) }) { handle(.caught(id: id)) }
      case .place(let placements, let behind):
        place(placements, above: behind)
        UserDefaults.standard.set(placements.map(\.window.id), forKey: "open")
      case .openApp:
        if let app { NSWorkspace.shared.openApplication(at: app, configuration: .init()) }
      case .deselectApp:
        // This program has no windows, so nothing is selected while it is active.
        DispatchQueue.main.async { NSApp.activate(ignoringOtherApps: true) }
      default: break
      }
    }
  }

  func pressed(appKey name: String) {
    guard let path = NSWorkspace.shared.fullPath(forApplication: name) else {
      return report("There is no app called \(name).")
    }
    let url = URL(fileURLWithPath: path).standardizedFileURL
    let running = NSWorkspace.shared.runningApplications.first {
      $0.bundleURL?.standardizedFileURL == url
    }
    handle(.appKey(app: running?.processIdentifier), app: url)
  }

  private func command(_ action: Action) -> [String] {
    switch action {
    case .float(let id): ["layout --window-id \(id) floating"]
    case .move(let id, let workspace): ["move-node-to-workspace --window-id \(id) \(workspace)"]
    case .select(let id): ["focus --window-id \(id)"]
    case .show(let workspace): ["workspace \(workspace)"]
    case .mode(let mode): ["mode \(mode.rawValue)"]
    case .tileSelected(let workspace):
      (workspace.map { ["move-node-to-workspace --focus-follows-window \($0)"] } ?? [])
        + ["layout tiling", split]
    case .catchSelected(let workspace):
      [
        "test %{workspace} = \(scratchpadWorkspace) && layout floating"
          + " && move-node-to-workspace --focus-follows-window \(workspace)"
          + " && list-windows --focused --format %{window-id}"
      ]
    case .place, .openApp, .deselectApp: []
    }
  }
}

extension Event {
  /// From the arguments of a key.
  init?(_ words: [String]) {
    let direction = words.count > 1 ? Direction(rawValue: words[1]) : nil
    switch words.first {
    case "take": self = .take(to: words.count > 1 ? words[1] : nil)
    case "back": self = .back
    case "next": self = .next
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
