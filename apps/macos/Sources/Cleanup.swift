import AppKit
import Foundation

struct Hold: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

struct Ticket: Equatable {
  let run: Int, ref: String, key: String, path: String, cost: String
  let kib: Int64, device: dev_t, inode: ino_t
  var privateBytes: Int64? = nil
  var privateLabel: String { privateBytes.map { gb(Double($0) / 1e9, digits: 2) } ?? "Unmeasured" }
  var description: String {
    """
    Scan \(run) · \(ref) · \(gb(Double(kib)*1024/1e9, digits: 2))
    \(path)

    APFS private file data · \(privateLabel)
    Shared by projects on this Mac. \(cost)
    You can restore the folder from Trash. Moving it there does not free disk space until it is permanently removed.
    """
  }
}

struct Receipt: Codable, Identifiable {
  let id: String, run: Int, ref: String, path: String, kib: Int64, time: Date, before: Double?
  var after: Double?, destination: String?, state: String
  var privateBytes: Int64? = nil
  var observedDelta: Double? {
    guard let before, let after else { return nil }
    return after - before
  }
  static var folder: URL { root.appendingPathComponent("receipts") }
  func save() throws {
    try FileManager.default.createDirectory(
      at: Self.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let file = Self.folder.appendingPathComponent(id + ".json")
    try JSONEncoder().encode(self).write(to: file, options: .atomic)
  }
  static func all() throws -> [Receipt] {
    if !FileManager.default.fileExists(atPath: folder.path) { return [] }
    return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
      .filter { $0.pathExtension == "json" }.map {
        try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: $0))
      }.sorted { $0.time > $1.time }
  }
}

enum Cleanup {
  // No scan command, arbitrary path or user-supplied tool is executable.
  static let locations = [
    "path:pip": ["Library/Caches/pip", ".cache/pip"],
    "path:npm": [".npm/_cacache"],
    "path:yarn": ["Library/Caches/Yarn", ".cache/yarn"],
    "path:bun": [".bun/install/cache"],
    "path:cocoapods": ["Library/Caches/CocoaPods"],
  ]
  static func candidate(_ row: Row) -> Bool {
    supports(row) && row.includedIn == nil && (row.size ?? 0) > 0
  }
  static func supports(_ row: Row) -> Bool {
    guard !row.locked, row.category == "caches", row.paths.count == 1,
      let paths = locations[row.key]
    else { return false }
    return paths.contains { home.appendingPathComponent($0).path == row.paths[0] }
  }
  struct Evidence: Decodable {
    struct Item: Decodable {
      let id: String, key: String, category: String, target: String, size_kb: Int64
      let confidence: String, included_in: String, priority: String, breaks: String
    }
    let run: Int, host: String, row: Item
  }

  static func probe(_ executable: String, _ arguments: [String], timeout: Double = 12) throws
    -> Data
  {
    let p = Process()
    let pipe = Pipe()
    let errors = Pipe()
    p.executableURL = URL(fileURLWithPath: executable)
    p.arguments = arguments
    p.environment = scanEnvironment
    p.currentDirectoryURL = home
    p.standardOutput = pipe
    p.standardError = errors
    p.standardInput = FileHandle.nullDevice
    try p.run()
    let timer = DispatchWorkItem { if p.isRunning { p.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: timer)
    defer { timer.cancel() }
    let output = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let warnings = errors.fileHandleForReading.readDataToEndOfFile()
    guard p.terminationStatus == 0, warnings.isEmpty else {
      throw Hold(
        "Could not verify \(URL(fileURLWithPath:executable).lastPathComponent). No changes made.")
    }
    return output
  }
  static func liveUse(_ path: String, _ key: String) throws {
    let processes = String(
      decoding: try probe("/bin/ps", ["-Aww", "-o", "pid=,command="]), as: UTF8.self)
    let files = String(
      decoding: try probe("/usr/sbin/lsof", ["-nP", "-Fpn", "-u", String(getuid())]), as: UTF8.self)
    guard !processes.isEmpty, files.hasPrefix("p"), files.contains("\nn/") else {
      throw Hold("Live-use evidence is unavailable.")
    }
    let tool = [
      "path:pip": "pip[0-9.]*", "path:npm": "npm|npm-cli\\.js|npx", "path:yarn": "yarn|yarn\\.js",
      "path:bun": "bun", "path:cocoapods": "pod",
    ][key]!
    let pattern = "(^|[ /])(" + tool + ")([ ]|$)"
    for line in processes.split(separator: "\n") {
      if line.localizedCaseInsensitiveContains(path)
        || line.range(of: pattern, options: .regularExpression) != nil
      {
        throw Hold(
          "A process may be using this cache (PID \(line.split(separator:" ").first ?? "?")).")
      }
    }
    var pid = ""
    for line in files.split(separator: "\n") {
      if line.first == "p" { pid = String(line.dropFirst()) }
      if line.first == "n" && line.lowercased().hasPrefix("n" + path.lowercased()) {
        throw Hold("A file or working directory is in use (PID \(pid)).")
      }
    }
  }
  static func prepare(run: Int, ref: String, owningLock: Bool = false) throws -> Ticket {
    let scan = try Snapshot.read(owningLock: owningLock)
    let now = Int(Date().timeIntervalSince1970)
    guard validRef(ref), run == scan.run, run <= now, run > now - 86400 else {
      throw Hold("This scan is outdated. Scan again and review the new row IDs.")
    }
    guard let row = scan.rows.first(where: { $0.ref == ref }), supports(row) else {
      throw Hold("Only a single supported package cache can be moved. This row is review-only.")
    }
    let saved = try JSONDecoder().decode(
      Evidence.self, from: probe("/bin/bash", [script.path, "--show", String(run), ref, "--json"]))
    let item = saved.row
    let path = row.paths[0]
    guard saved.run == run, saved.host == scan.host, item.key == row.key, item.category == "caches",
      item.id == ref, item.target == path, item.priority == "normal", item.confidence == "high",
      item.included_in == "-", item.size_kb > 0, item.size_kb < Int64.max / 1024,
      Double(item.size_kb) * 1024 / 1e9 == row.size, item.breaks == row.cost
    else { throw Hold("Saved evidence does not match a high-confidence, independent cache.") }
    var st = stat()
    guard lstat(path, &st) == 0, URL(fileURLWithPath: path).resolvingSymlinksInPath().path == path
    else { throw Hold("The cache moved, is missing or is a link.") }
    let du = try probe("/usr/bin/du", ["-sk", path])
    guard
      String(decoding: du, as: UTF8.self).split(separator: "\t").first.map(String.init)
        == String(item.size_kb)
    else { throw Hold("Size changed. Scan again.") }
    try liveUse(path, row.key)
    let deadline = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) + 12_000_000_000
    var allocation: Int64 = -1
    guard cache_tree_safe(path, Int64(run), deadline, &allocation) == 1 else {
      throw Hold(
        "Cache changed, is shared or could not be fully verified. Scan again after activity stops.")
    }
    return Ticket(
      run: run, ref: ref, key: row.key, path: path, cost: row.cost, kib: item.size_kb,
      device: st.st_dev, inode: st.st_ino, privateBytes: allocation >= 0 ? allocation : nil)
  }

  static func apply(_ ticket: Ticket) throws -> Receipt {
    let lock = root.appendingPathComponent("lock").path
    _ = try probe("/usr/bin/shlock", ["-f", lock, "-p", String(getpid())])
    defer { _ = unlink(lock) }  // Release only the ephemeral scanner mutex.
    let fresh = try prepare(run: ticket.run, ref: ticket.ref, owningLock: true)
    guard fresh == ticket else { throw Hold("The target changed during review.") }
    var receipt = Receipt(
      id: UUID().uuidString, run: fresh.run, ref: fresh.ref, path: fresh.path, kib: fresh.kib,
      time: Date(), before: currentFree(), after: nil, destination: nil, state: "pending",
      privateBytes: fresh.privateBytes)
    try receipt.save()
    var destination: NSURL?
    var st = stat()
    guard lstat(fresh.path, &st) == 0, st.st_dev == fresh.device, st.st_ino == fresh.inode else {
      throw Hold("Target identity changed.")
    }
    do {
      try FileManager.default.trashItem(
        at: URL(fileURLWithPath: fresh.path), resultingItemURL: &destination)
    } catch {
      receipt.state = "failed"
      try? receipt.save()
      throw error
    }
    receipt.destination = destination?.path
    receipt.after = currentFree()
    receipt.state = lstat(fresh.path, &st) == -1 && errno == ENOENT ? "trashed" : "check_required"
    do { try receipt.save() } catch {
      throw Hold(
        "Move completed but the receipt could not be finalized. Check Trash before continuing.")
    }
    return receipt
  }
}
