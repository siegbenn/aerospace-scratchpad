import AppKit

enum ConnectionError: Error { case notRunning, incompatible }

/// An open connection to AeroSpace. Starting its command line tool for every
/// command would take several times as long.
final class AeroSpace {
  private let connection: FileHandle

  init() throws {
    let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    withUnsafeMutableBytes(of: &address.sun_path) {
      $0.copyBytes(from: "/tmp/bobko.aerospace-\(NSUserName()).sock".utf8)
    }
    let result = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
      }
    }
    connection = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    // Both sides start with the version of the protocol.
    guard result == 0, send(number: 1), let version = readNumber() else {
      throw ConnectionError.notRunning
    }
    guard version == 1 else { throw ConnectionError.incompatible }
  }

  /// Runs commands together, so nothing is drawn in between, and returns the lines
  /// they printed. Those that do not name a window act on this one, or else on the
  /// selected one.
  @discardableResult
  func run(_ request: Request) -> [String] {
    let text = request.commands.joined(separator: "; ")
    let arguments = request.isPlain ? text.components(separatedBy: " ") : ["eval", text]
    guard send(arguments, window: request.window), let answer = readMessage() else {
      exit(1) // AeroSpace quit
    }
    // 1 also means that a condition or a check did not hold.
    if let code = answer["exitCode"] as? Int, code > 1 {
      log("AeroSpace refused: \(text)\n\(answer["stderr"] as? String ?? "")")
    }
    return lines(of: answer)
  }

  /// What AeroSpace shows right now. Always asked for again, because events can
  /// arrive after things have changed. By a key, because `eval` is not harmless: see
  /// `Request.isPlain`.
  func look() -> Desktop {
    let lines = press("l", in: "start")
    guard lines.count > 1 else {
      report("The scratchpad does not understand this version of AeroSpace.")
      exit(1)
    }
    var now = Desktop()
    now.mode = Mode(rawValue: lines[0]) ?? .main
    now.workspace = lines[1]
    for line in lines.dropFirst(2) {
      let words = line.split(separator: " ").map(String.init)
      guard words.count == 6, let id = Int(words[0]), let native = Int(words[1]),
        let app = pid_t(words[2])
      else { continue }
      now.windows.append(
        .init(
          window: Window(id: id, native: native, app: app), workspace: words[3], layout: words[4],
          bundle: words[5]))
    }
    // No such line on an empty workspace.
    if lines.count > 2, let id = Int(lines[2]) {
      now.selected = now.windows.first { $0.window.id == id }?.window
    }
    return now.refreshed()
  }

  /// Runs a key's commands, which may start programs, unlike `run`, and returns the
  /// lines they printed.
  @discardableResult
  func press(_ key: String, in mode: String) -> [String] {
    guard send(["trigger-binding", "--mode", mode, key]), let answer = readMessage() else {
      exit(1)
    }
    return lines(of: answer)
  }

  /// Calls `handler` with each event from now on.
  func subscribe(to events: [String], _ handler: @escaping ([String: Any]) -> Void) {
    guard send(["subscribe"] + events) else { exit(1) }
    Thread.detachNewThread {
      while let event = self.readMessage() { handler(event) }
      exit(1)
    }
  }

  // MARK: Messages: a length, then JSON

  private func lines(of answer: [String: Any]) -> [String] {
    (answer["stdout"] as? String ?? "").split(separator: "\n").map(String.init)
  }

  private func send(_ arguments: [String], window: Int? = nil) -> Bool {
    let request: [String: Any] = [
      "args": arguments, "stdin": "", "windowId": window ?? NSNull(), "workspace": NSNull(),
    ]
    guard let data = try? JSONSerialization.data(withJSONObject: request) else { return false }
    return send(number: UInt32(data.count)) && (try? connection.write(contentsOf: data)) != nil
  }

  private func send(number: UInt32) -> Bool {
    (try? connection.write(contentsOf: withUnsafeBytes(of: number) { Data($0) })) != nil
  }

  private func readMessage() -> [String: Any]? {
    readNumber().flatMap { read(Int($0)) }
      .flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
  }

  private func readNumber() -> UInt32? {
    read(4)?.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
  }

  private func read(_ count: Int) -> Data? {
    var data = Data()
    while data.count < count {
      guard let more = try? connection.read(upToCount: count - data.count), !more.isEmpty else {
        return nil
      }
      data += more
    }
    return data
  }
}

extension Desktop {
  /// With what macOS knows, which takes no time to ask for.
  func refreshed() -> Desktop {
    var now = self
    now.activeApp = NSWorkspace.shared.frontmostApplication?.processIdentifier
    now.area = screenArea()
    now.time = ProcessInfo.processInfo.systemUptime
    return now
  }
}
