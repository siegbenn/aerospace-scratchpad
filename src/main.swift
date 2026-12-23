// An Omarchy-style scratchpad for AeroSpace. README.md explains it.
//
//   aerospace-scratchpad               for launchd: keeps `run` running
//   aerospace-scratchpad run <key> <split> [<app>=<ws>...]
//                                      for AeroSpace: the scratchpad itself, the key
//                                      that opens it, and where apps start
//   aerospace-scratchpad app <name>    open or select an app
//   aerospace-scratchpad <key> [<to>]  the other keys, see `Event.init`
import AppKit

signal(SIGPIPE, SIG_IGN)

// The keys run the program again, which passes its arguments on.
let keyPressed = Notification.Name("aerospace-scratchpad")
let arguments = Array(CommandLine.arguments.dropFirst())

switch arguments.first {
case nil: keepRunning()
case "run" where arguments.count >= 3:
  let homes = arguments.dropFirst(3).map { $0.components(separatedBy: "=") }
  run(key: arguments[1], split: arguments[2], homes: Dictionary(homes.map { ($0[0], $0.last!) }) { $1 })
case "app" where arguments.count == 2 && !isRunning():
  // The app keys work without the scratchpad too.
  try Process.run(URL(fileURLWithPath: "/usr/bin/open"), arguments: ["-a", arguments[1]])
case "app" where arguments.count == 2: send(arguments)
case _ where Event(arguments) != nil: send(arguments)
default:
  print("aerospace-scratchpad: unknown arguments: \(arguments.joined(separator: " "))")
  exit(2)
}

func send(_ arguments: [String]) {
  DistributedNotificationCenter.default().postNotificationName(
    keyPressed, object: arguments.joined(separator: "\n"), deliverImmediately: true)
}

func run(key: String, split: String, homes: [String: String]) -> Never {
  exitWithLauncher()
  guard let commands = try? AeroSpace(), let events = try? AeroSpace() else { exit(1) }
  let app = NSApplication.shared
  app.setActivationPolicy(.accessory)

  // Not the main thread, which must never wait for this either: AeroSpace asks the
  // active app about its windows, and that can be this program. Both would wait for
  // each other until AeroSpace gives up after a second. So the observers below do
  // not get this as their queue, because then the sender waits.
  let queue = DispatchQueue(label: "scratchpad", qos: .userInteractive)
  var program: Program!
  let menuBar = MenuBar { window in queue.async { program.handle(.reveal(window)) } }
  queue.sync {
    program = Program(commands, split: split, homes: homes, on: queue) { windows in
      DispatchQueue.main.async { menuBar.show(windows) }
    }
  }

  NSWorkspace.shared.notificationCenter.addObserver(
    forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil
  ) {
    let app = $0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    if let app { queue.async { program.handle(.activated(app: app.processIdentifier)) } }
  }
  DistributedNotificationCenter.default().addObserver(
    forName: keyPressed, object: nil, queue: nil
  ) {
    let words = ($0.object as? String ?? "").components(separatedBy: "\n")
    queue.async {
      if words.count == 2, words[0] == "app" {
        program.pressed(appKey: words[1])
      } else if let event = Event(words) {
        program.handle(event)
      }
    }
  }
  // These only matter to the menu bar: windows can be dragged over each other, and
  // apps hidden or quit, without any event from AeroSpace.
  let refresh = { queue.async { program.refreshHidden() } }
  NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { _ in refresh() }
  for name in [
    NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
    NSWorkspace.didTerminateApplicationNotification,
  ] {
    NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: nil) { _ in
      refresh()
    }
  }
  // Several events can come at once, and one look covers them all.
  let changes = DispatchSource.makeUserDataAddSource(queue: queue)
  changes.setEventHandler { program.handle(.changed) }
  changes.resume()
  events.subscribe(
    to: [
      "focus-changed", "focused-workspace-changed", "mode-changed", "window-detected",
      "binding-triggered",
    ]
  ) { event in
    guard event["_event"] as? String == "binding-triggered" else { return changes.add(data: 1) }
    // The key does nothing by itself. If it switched to the scratchpad's mode, the menu
    // bar would show that for a moment even when there is nothing to open. Starting
    // this program again, like the other keys do, would take longer.
    if event["mode"] as? String == "main", event["binding"] as? String == key {
      queue.async { program.handle(.toggle) }
    } else {
      refresh() // any key can change what covers what
    }
  }
  app.run()
  exit(0)
}
