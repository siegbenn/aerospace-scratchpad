// An Omarchy-style scratchpad for AeroSpace.
//
//   aerospace-scratchpad                      run in the background
//   aerospace-scratchpad toggle               show or hide the scratchpad
//   aerospace-scratchpad take <split> [<ws>]  tile the selected window here or on
//                                             a workspace, then run <split>
import AppKit

let arguments = CommandLine.arguments.dropFirst()
switch arguments.first {
case nil:
  let app = NSApplication.shared
  app.setActivationPolicy(.accessory)
  let scratchpad = Scratchpad()
  subscribe { scratchpad.focusChanged(to: $0.windowId, on: $0.workspace) }
  app.run()
case "toggle":
  toggleScratchpad()
case "take" where arguments.count >= 2:
  post(taken, arguments.dropFirst().joined(separator: "\n"))
default:
  print("usage: aerospace-scratchpad [toggle | take <split> [<workspace>]]")
  exit(2)
}
