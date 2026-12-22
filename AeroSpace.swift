import AppKit

// AeroSpace's command line tool. The Nix build fills in the path.
private let aerospacePath = "@aerospace@"

/// Runs AeroSpace commands together, which is much faster than one by one, and
/// returns the lines they printed.
@discardableResult
func aerospace(_ commands: [String]) -> [String] {
  runAerospace(["eval", commands.joined(separator: "; ")])
}

@discardableResult
func aerospace(_ commands: String...) -> [String] {
  aerospace(commands)
}

@discardableResult
func runAerospace(_ arguments: [String]) -> [String] {
  let process = Process()
  let output = Pipe()
  process.executableURL = URL(fileURLWithPath: aerospacePath)
  process.arguments = arguments
  process.standardOutput = output
  process.standardError = FileHandle.nullDevice
  guard (try? process.run()) != nil else { return [] }
  let data = output.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
}

/// Calls `handler` on the queue when another window or workspace is
/// selected. Exits when AeroSpace does, and launchd starts the program again.
func onSelection(on queue: DispatchQueue, _ handler: @escaping () -> Void) {
  let process = Process()
  let output = Pipe()
  process.executableURL = URL(fileURLWithPath: aerospacePath)
  process.arguments = ["subscribe", "focus-changed", "focused-workspace-changed"]
  process.standardOutput = output
  guard (try? process.run()) != nil else { exit(1) }

  Thread.detachNewThread {
    while !output.fileHandleForReading.availableData.isEmpty {
      queue.async(execute: handler)
    }
    exit(1)
  }
}
