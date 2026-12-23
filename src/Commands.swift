// The rules' actions as AeroSpace commands. Also without side effects, so that the
// tests can run the very same commands.

/// Commands that run together, so that nothing is drawn in between.
struct Request: Equatable {
  var commands: [String] = []
  /// What commands act on that do not name a window. Otherwise the selected one.
  var window: Int?

  /// A single command can go without `eval`. That makes AeroSpace forget where to put
  /// the windows back after a locked screen, and selecting something does not.
  var isPlain: Bool { commands.count == 1 && !commands[0].contains("&&") }
}

/// One request if possible. Splitting takes several commands for one window, which can
/// only be named for the whole request, so each tiled window ends one.
func requests(for actions: [Action], split: String) -> [Request] {
  var all = [Request()]
  for action in actions {
    all[all.count - 1].commands += commands(for: action, split: split)
    if case .tile(let id, _, _) = action {
      all[all.count - 1].window = id
      all.append(Request())
    }
  }
  return all.filter { !$0.commands.isEmpty }
}

private func commands(for action: Action, split: String) -> [String] {
  switch action {
  case .float(let id, let workspace):
    [
      "layout --window-id \(id) floating",
      "move-node-to-workspace --window-id \(id) \(workspace)",
    ]
  case .tile(_, let workspace, let follow):
    // AeroSpace adds a moved window at the end, but tiles a floating one beside the
    // last one used. So it floats for an instant, like in commands.nix.
    [
      "move-node-to-workspace \(follow ? "--focus-follows-window " : "")\(workspace)",
      "layout floating", "layout tiling", split,
    ]
  case .select(let id): ["focus --window-id \(id)"]
  case .show(let workspace): ["workspace \(workspace)"]
  case .mode(let mode): ["mode \(mode.rawValue)"]
  case .catchSelected(let workspace):
    [
      "test %{workspace} = \(scratchpadWorkspace) && layout floating"
        + " && move-node-to-workspace --focus-follows-window \(workspace)"
        + " && list-windows --focused --format %{window-id}"
    ]
  case .place, .raise, .unminimize, .openApp, .deselectApp: []
  }
}
