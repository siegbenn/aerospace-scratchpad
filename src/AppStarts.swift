import Foundation

// Where apps start, as a state machine of its own for each app:
//
//   absent -> starting    its first window appears
//   starting -> settled   a few seconds later
//   any -> absent         its last window is gone
//
// Only windows that appear while an app is starting go to its workspace. An app can
// open several, together or one after the other. Once it has settled, windows stay
// where they are put.

struct AppStarts {
  static let duration: TimeInterval = 3

  /// Workspaces, by app identifier.
  let homes: [String: String]
  private var known: Set<Int>
  private var started: [Int32: TimeInterval] = [:]

  /// The windows that are open already count as settled.
  init(homes: [String: String], _ now: Desktop) {
    self.homes = homes
    known = Set(now.windows.map(\.window.id))
  }

  func isNew(_ placed: Desktop.Placed) -> Bool { !known.contains(placed.window.id) }

  /// The windows of starting apps that have appeared since the last look. `hidden` ones
  /// are still open.
  mutating func arrivals(_ now: Desktop, hidden: Set<Window>) -> [Desktop.Placed] {
    let new = now.windows.filter(isNew)
    for app in Set(new.map(\.window.app)) {
      let isFirst = !now.windows.contains { $0.window.app == app && known.contains($0.window.id) }
      if isFirst { started[app] = now.time }
    }
    known = Set(now.windows.map(\.window.id)).union(hidden.map(\.id))
    started = started.filter { now.time - $0.value < Self.duration }

    return new.filter {
      homes[$0.bundle] != nil && started[$0.window.app] != nil && !$0.isHidden
    }
  }
}
