import Foundation

// Sizing windows needs the Accessibility permission, which AeroSpace has and passes
// on to what it starts. So launchd keeps this small launcher running, which has
// AeroSpace start the scratchpad. They watch each other, and end together.

private let files = NSTemporaryDirectory() + "aerospace-scratchpad"

/// The scratchpad holds this for as long as it runs.
private func openLock() -> Int32 { open(files + ".lock", O_CREAT | O_RDWR | O_CLOEXEC, 0o600) }

func isRunning() -> Bool {
  let lock = openLock()
  defer { close(lock) }
  return flock(lock, LOCK_EX | LOCK_NB) != 0
}

func keepRunning() -> Never {
  let lock = openLock()
  flock(lock, LOCK_EX) // waits for the last one to end
  flock(lock, LOCK_UN)
  try? "\(getpid())".write(toFile: files + ".pid", atomically: true, encoding: .utf8)

  var reported = false
  while true {
    do {
      try AeroSpace().press("a", in: "start")
      break
    } catch ConnectionError.incompatible {
      if !reported { report("The scratchpad does not work with this version of AeroSpace.") }
      reported = true
    } catch {} // AeroSpace is still starting
    usleep(500_000)
  }
  for _ in 1...50 where !isRunning() { usleep(100_000) }
  if !isRunning() { log("AeroSpace did not start the scratchpad.") }
  flock(lock, LOCK_EX) // waits for the scratchpad to end
  exit(1) // launchd starts both again
}

private var launcher: DispatchSourceProcess?

func exitWithLauncher() {
  flock(openLock(), LOCK_EX)
  let text = try? String(contentsOfFile: files + ".pid", encoding: .utf8)
  guard let pid = text.flatMap({ pid_t($0) }), kill(pid, 0) == 0 else { exit(1) }
  launcher = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .global())
  launcher?.setEventHandler { exit(0) }
  launcher?.resume()
}

// MARK: Problems

/// To ~/Library/Logs/aerospace-scratchpad.log.
func log(_ message: String) {
  let line = "\(Date().formatted(.iso8601)) \(message)\n"
  let path = NSHomeDirectory() + "/Library/Logs/aerospace-scratchpad.log"
  let file = open(path, O_CREAT | O_WRONLY | O_APPEND, 0o600)
  _ = line.withCString { write(file, $0, strlen($0)) }
  close(file)
}

/// The same, and as a notification.
func report(_ message: String) {
  log(message)
  let script = "on run argv\ndisplay notification (item 1 of argv) with title \"Scratchpad\"\nend run"
  _ = try? Process.run(
    URL(fileURLWithPath: "/usr/bin/osascript"), arguments: ["-e", script, message])
}
