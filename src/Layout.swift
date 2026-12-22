import CoreGraphics

/// How the open scratchpad's windows are arranged.
struct Layout {
  var size: CGFloat = 0.84 // of the screen
  var isStacked = false
  var filled: Window? // covers the whole screen

  func placements(of windows: [Window], in area: CGRect) -> [Placement] {
    let inset = (1 - size) / 2
    let frames = tiles(
      windows.count, in: area.insetBy(dx: area.width * inset, dy: area.height * inset),
      sideBySide: !isStacked)
    return zip(windows, frames).map {
      Placement(window: $0, frame: $0 == filled ? area : $1.integral)
    }
  }

  /// The nearest window on that side.
  func neighbor(
    of window: Window, _ direction: Direction, among windows: [Window], in area: CGRect
  ) -> Window? {
    var layout = self
    layout.filled = nil
    let all = layout.placements(of: windows, in: area)
    guard let from = all.first(where: { $0.window == window })?.frame else { return nil }
    func distance(_ to: CGRect) -> CGFloat {
      switch direction {
      case .left: from.minX - to.maxX
      case .right: to.minX - from.maxX
      case .up: from.minY - to.maxY
      case .down: to.minY - from.maxY
      }
    }
    func overlap(_ to: CGRect) -> CGFloat {
      switch direction {
      case .left, .right: min(from.maxY, to.maxY) - max(from.minY, to.minY)
      case .up, .down: min(from.maxX, to.maxX) - max(from.minX, to.minX)
      }
    }
    return all.filter { distance($0.frame) >= 0 && overlap($0.frame) > 0 }
      .min { distance($0.frame) < distance($1.frame) }?.window
  }

  /// Each window halves what is left, like the tiled workspaces.
  private func tiles(_ count: Int, in area: CGRect, sideBySide: Bool) -> [CGRect] {
    guard count > 1 else { return count == 1 ? [area] : [] }
    let gap: CGFloat = 8
    var first = area
    var rest = area
    if sideBySide {
      first.size.width = (area.width - gap) / 2
      rest.size.width = first.width
      rest.origin.x = first.maxX + gap
    } else {
      first.size.height = (area.height - gap) / 2
      rest.size.height = first.height
      rest.origin.y = first.maxY + gap
    }
    return [first] + tiles(count - 1, in: rest, sideBySide: !sideBySide)
  }
}
