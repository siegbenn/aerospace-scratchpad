// An Omarchy-style scratchpad for AeroSpace. See Scratchpad.swift for the rules.
//
//   aerospace-scratchpad                      for launchd: keeps `run` running
//   aerospace-scratchpad run                  for AeroSpace: the scratchpad itself
//   aerospace-scratchpad take <split> [<ws>]  tile the selected window here or on
//                                             a workspace, then run <split>
//   aerospace-scratchpad app <name>           open or select an app
//   aerospace-scratchpad back                 go to the last workspace
//   aerospace-scratchpad next                 go to the next workspace in use
import AppKit

signal(SIGPIPE, SIG_IGN)

// The keys run the program again, which passes its arguments on.
let keyPressed = Notification.Name("aerospace-scratchpad")
let arguments = Array(CommandLine.arguments.dropFirst())

switch arguments.first {
case nil: keepRunning()
case "run": runScratchpad()
case "app" where arguments.count > 1 && !isRunning():
  // The app keys work without the scratchpad too.
  try Process.run(URL(fileURLWithPath: "/usr/bin/open"), arguments: ["-a", arguments[1]])
default:
  DistributedNotificationCenter.default().postNotificationName(
    keyPressed, object: arguments.joined(separator: "\n"), deliverImmediately: true)
}

func runScratchpad() -> Never {
  exitWithLauncher()
  guard let commands = AeroSpace(), let events = AeroSpace() else { exit(1) }
  let app = NSApplication.shared
  app.setActivationPolicy(.accessory)

  // Not the main thread, which must never wait for this either: AeroSpace asks the
  // active app about its windows, and that can be this program. Both would wait for
  // each other until AeroSpace gives up after a second. So the observers below do
  // not get this as their queue, because then the sender waits.
  let queue = DispatchQueue(label: "scratchpad", qos: .userInteractive)
  let scratchpad = queue.sync { Scratchpad(commands) }

  NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil
  ) {
    let app = $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    if let app { queue.async { scratchpad.activated(app.processIdentifier) } }
  }
  DistributedNotificationCenter.default().addObserver(
    forName: keyPressed, object: nil, queue: nil
  ) {
    let words = ($0.object as? String ?? "").components(separatedBy: "\n")
    queue.async {
      switch words[0] {
      case "take" where words.count > 1:
        scratchpad.take(splitting: words[1], to: words.count > 2 ? words[2] : nil)
      case "app" where words.count > 1: scratchpad.select(app: words[1])
      case "back": scratchpad.goBack()
      case "next": scratchpad.goToNext()
      default: break
      }
    }
  }
  // Several events can come at once, and one look covers them all.
  let changes = DispatchSource.makeUserDataAddSource(queue: queue)
  changes.setEventHandler { scratchpad.update() }
  changes.resume()
  events.subscribe(to: ["focus-changed", "focused-workspace-changed", "mode-changed"]) { _ in
    changes.add(data: 1)
  }
  app.run()
  exit(0)
}
