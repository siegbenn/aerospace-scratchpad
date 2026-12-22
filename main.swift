// An Omarchy-style scratchpad for AeroSpace. See Scratchpad.swift for the rules.
//
//   aerospace-scratchpad                      run in the background
//   aerospace-scratchpad toggle               open or close the scratchpad
//   aerospace-scratchpad take <split> [<ws>]  tile the selected window here or on
//                                             a workspace, then run <split>
//   aerospace-scratchpad back                 go to the last workspace
//   aerospace-scratchpad next                 go to the next workspace in use
//   aerospace-scratchpad arrange              size the windows (internal)
import AppKit

// The keys run the program again, which passes its arguments on.
let keyPressed = Notification.Name("aerospace-scratchpad")
let arguments = Array(CommandLine.arguments.dropFirst())

switch arguments.first {
case nil:
  let app = NSApplication.shared
  app.setActivationPolicy(.accessory)
  // Not the main thread: AeroSpace asks the active app about its windows, and
  // that can be this program while it waits for AeroSpace.
  let queue = DispatchQueue(label: "scratchpad")
  let operations = OperationQueue()
  operations.underlyingQueue = queue
  let scratchpad = queue.sync { Scratchpad() }
  DistributedNotificationCenter.default().addObserver(
    forName: keyPressed, object: nil, queue: operations
  ) {
    let words = ($0.object as? String ?? "").components(separatedBy: "\n")
    switch words[0] {
    case "toggle": scratchpad.toggle()
    case "take" where words.count > 1:
      scratchpad.take(splitting: words[1], to: words.count > 2 ? words[2] : nil)
    case "back": scratchpad.goBack()
    case "next": scratchpad.goToNext()
    default: break
    }
  }
  onSelection(on: queue) { scratchpad.update() }
  app.run()
case "arrange":
  arrange()
default:
  DistributedNotificationCenter.default().postNotificationName(
    keyPressed, object: arguments.joined(separator: "\n"), deliverImmediately: true)
}
