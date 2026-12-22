import AppKit

// AeroSpace's command line tool. The Nix build fills in the path.
let aerospacePath = "@aerospace@"

/// Runs AeroSpace commands and returns the lines they printed. One call with
/// several commands, separated by `;`, is much faster than several calls.
@discardableResult
func aerospace(_ commands: String...) -> [String] {
  let process = Process()
  let output = Pipe()
  process.executableURL = URL(fileURLWithPath: aerospacePath)
  process.arguments = ["eval", commands.joined(separator: "; ")]
  process.standardOutput = output
  process.standardError = FileHandle.nullDevice
  guard (try? process.run()) != nil else { return [] }
  let data = output.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
}

struct Event: Decodable {
  let windowId: Int?
  let workspace: String?
}

/// Calls `handler` on the main thread for each focus or workspace change. Exits
/// when AeroSpace does, and launchd starts the program again.
func subscribe(_ handler: @escaping (Event) -> Void) {
  let process = Process()
  let output = Pipe()
  process.executableURL = URL(fileURLWithPath: aerospacePath)
  process.arguments = ["subscribe", "focus-changed", "focused-workspace-changed"]
  process.standardOutput = output
  guard (try? process.run()) != nil else { exit(1) }

  Thread.detachNewThread {
    while let line = readLine(from: output.fileHandleForReading) {
      guard let event = try? JSONDecoder().decode(Event.self, from: line) else { continue }
      DispatchQueue.main.async { handler(event) }
    }
    exit(1)
  }
}

private var unread = Data()

private func readLine(from file: FileHandle) -> Data? {
  while true {
    if let end = unread.firstIndex(of: UInt8(ascii: "\n")) {
      let line = Data(unread[..<end])
      unread = Data(unread[unread.index(after: end)...])
      return line
    }
    let more = file.availableData
    if more.isEmpty { return nil }
    unread.append(more)
  }
}
