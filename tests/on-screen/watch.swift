import CoreGraphics
import Foundation

// watch <native>:<name>... -- <command>
// Runs the command and prints each different state of the screen until nothing has
// changed for 0.4 seconds: the milliseconds and the named windows, the front one first.

let end = CommandLine.arguments.firstIndex(of: "--")!
let words = CommandLine.arguments.dropFirst(end + 1)
let names = Dictionary(
  CommandLine.arguments[1..<end].map { $0.split(separator: ":").map(String.init) }.map { (Int($0[0])!, $0[1]) }
) { $1 }
let area = CGDisplayBounds(CGMainDisplayID()).insetBy(dx: 10, dy: 10)

func state() -> String {
  let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
  return (list as! [[String: Any]]).compactMap { window in
    let frame = CGRect(dictionaryRepresentation: window["kCGWindowBounds"] as! CFDictionary)!
    // AeroSpace keeps the windows of other workspaces in a corner.
    guard let name = names[window["kCGWindowNumber"] as! Int], frame.intersects(area) else { return nil }
    return "\(name) \(Int(frame.minX)) \(Int(frame.minY)) \(Int(frame.width)) \(Int(frame.height))"
  }.joined(separator: "|")
}

var last = state()
print("0|" + last)
let command = Process()
command.executableURL = URL(fileURLWithPath: words.first!)
command.arguments = Array(words.dropFirst())
command.standardError = FileHandle.nullDevice
let start = Date()
var changed = start
try! command.run()
while Date().timeIntervalSince(changed) < 0.4 {
  let now = state()
  if now != last {
    changed = Date()
    print("\(Int(changed.timeIntervalSince(start) * 1000))|" + now)
  }
  last = now
  usleep(3000)
}
