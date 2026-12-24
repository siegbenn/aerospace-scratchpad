import CoreGraphics

/// Where the scratchpad's windows are. Each stays where you put it, at the size you gave
/// it, and nothing here arranges one because of another.
struct Layout {
  /// The normal size, and the largest one a window starts with. Of the screen.
  static let normal: CGFloat = 0.84
  static let step: CGFloat = 0.08

  /// Kept while the scratchpad is closed, and by the program when it restarts.
  private(set) var frames: [Window: CGRect]
  var filled: Window? { didSet { filledFrame = nil } } // covers the whole screen, for now
  private var filledFrame: CGRect? // as large as its app allows

  init(frames: [Window: CGRect] = [:]) { self.frames = frames }

  /// `isQuiet` if you cannot have moved it since something here did.
  mutating func keep(_ frame: CGRect, for window: Window, isQuiet: Bool) {
    if window == filled {
      if filledFrame == nil, isQuiet { filledFrame = frame }
      if filledFrame == nil || filledFrame == frame { return }
      filled = nil // you moved it, so it no longer fills the screen
    }
    frames[window] = frame
  }
  mutating func forget(_ windows: Set<Window>) {
    frames = frames.filter { !windows.contains($0.key) }
  }

  /// Nil for a window that nothing is known of, which is best left where it is.
  func frame(of window: Window, in area: CGRect) -> CGRect? {
    if window == filled { return area }
    guard let frame = frames[window] else { return nil }
    // The screen may have been a larger one.
    let visible = frame.intersection(area)
    let isInReach = visible.width >= min(80, frame.width) && visible.height >= min(40, frame.height)
    return isInReach ? frame : centered(frame.size, in: area)
  }

  /// A window that comes in keeps its size, in the middle. Never exactly over another
  /// one, which would hide it.
  mutating func add(_ window: Window, size: CGSize, in area: CGRect) {
    var frame = centered(
      CGSize(
        width: min(size.width, area.width * Self.normal),
        height: min(size.height, area.height * Self.normal)), in: area)
    for _ in 1...9 where frames.values.contains(where: { $0.origin == frame.origin }) {
      frame = frame.offsetBy(dx: 32, dy: 32)
    }
    frames[window] = moved(frame, into: area)
  }

  mutating func reset(_ window: Window, in area: CGRect) {
    let size = CGSize(width: area.width * Self.normal, height: area.height * Self.normal)
    frames[window] = centered(size, in: area)
  }

  /// Around its middle, as far as the screen allows.
  mutating func resize(_ window: Window, by share: CGFloat, in area: CGRect) {
    guard let old = frames[window] else { return }
    func length(_ now: CGFloat, _ all: CGFloat) -> CGFloat {
      // Never smaller than this, unless it was already.
      min(max(now + all * share, min(now, all * 0.2)), all)
    }
    let size = CGSize(
      width: length(old.width, area.width), height: length(old.height, area.height))
    let new = CGRect(
      x: old.midX - size.width / 2, y: old.midY - size.height / 2,
      width: size.width, height: size.height)
    frames[window] = moved(new.integral, into: area)
  }

  /// They change places and keep their sizes.
  mutating func swap(_ a: Window, _ b: Window, in area: CGRect) {
    guard let first = frames[a], let second = frames[b] else { return }
    func move(_ frame: CGRect, to other: CGRect) -> CGRect {
      moved(
        frame.offsetBy(
          dx: (other.midX - frame.midX).rounded(), dy: (other.midY - frame.midY).rounded()),
        into: area)
    }
    frames[a] = move(first, to: second)
    frames[b] = move(second, to: first)
  }

  /// The nearest window on that side, by their middles, as they may overlap.
  func neighbor(of window: Window, _ direction: Direction, among windows: [Window]) -> Window? {
    guard let from = frames[window] else { return nil }
    var nearest: (window: Window, distance: CGFloat)?
    for other in windows where other != window {
      guard let to = frames[other] else { continue }
      let (dx, dy) = (to.midX - from.midX, to.midY - from.midY)
      let (ahead, aside) =
        switch direction {
        case .left: (-dx, dy)
        case .right: (dx, dy)
        case .up: (-dy, dx)
        case .down: (dy, dx)
        }
      let distance = hypot(dx, dy)
      if ahead > 0, ahead >= abs(aside), distance < nearest?.distance ?? .infinity {
        nearest = (other, distance)
      }
    }
    return nearest?.window
  }

  private func centered(_ size: CGSize, in area: CGRect) -> CGRect {
    let size = CGSize(width: min(size.width, area.width), height: min(size.height, area.height))
    return CGRect(
      x: (area.midX - size.width / 2).rounded(), y: (area.midY - size.height / 2).rounded(),
      width: size.width.rounded(.down), height: size.height.rounded(.down))
  }

  private func moved(_ frame: CGRect, into area: CGRect) -> CGRect {
    var frame = frame
    frame.size.width = min(frame.width, area.width)
    frame.size.height = min(frame.height, area.height)
    frame.origin.x = min(max(frame.minX, area.minX), area.maxX - frame.width)
    frame.origin.y = min(max(frame.minY, area.minY), area.maxY - frame.height)
    return frame
  }
}
