import Foundation

// One declared scratch directory per receipt. No transcript access or cleanup authority.
struct ScratchSession: Codable, Identifiable {
  let id: UUID
  let folder: String
  let device: dev_t
  let inode: ino_t
  let started: Date
  let initialBytes: Int64
  var finished: Date?
  var finalBytes: Int64?
  var observation: String = "measured"

  static var directory: URL { root.appendingPathComponent("sessions") }
  static func file(_ id: UUID, finished: Bool) -> URL {
    directory.appendingPathComponent(id.uuidString + (finished ? ".end.json" : ".begin.json"))
  }
  static func load(_ id: UUID) throws -> Self {
    let end = file(id, finished: true)
    let url = FileManager.default.fileExists(atPath: end.path) ? end : file(id, finished: false)
    let receipt = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    guard receipt.id == id else { throw Hold("Mismatched session receipt.") }
    return receipt
  }
  static func recent() throws -> [Self] {
    let fm = FileManager.default
    guard fm.fileExists(atPath: directory.path) else { return [] }
    let names = try fm.contentsOfDirectory(atPath: directory.path)
    return try names.filter { $0.hasSuffix(".begin.json") }.compactMap {
      UUID(uuidString: String($0.prefix(36)))
    }
    .map { try load($0) }.sorted { $0.started > $1.started }
  }
  func save() throws {
    try FileManager.default.createDirectory(
      at: Self.directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let data = try JSONEncoder().encode(self)
    let url = Self.file(id, finished: finished != nil)
    try data.write(to: url, options: .withoutOverwriting)
  }
  static func identity(_ path: String) throws -> stat {
    let url = URL(fileURLWithPath: path, isDirectory: true)
    var st = stat()
    var vol = statfs()
    guard path.hasPrefix(home.path + "/"), url.standardizedFileURL.path == path,
      url.resolvingSymlinksInPath().path == path,
      !root.path.hasPrefix(path + "/"), path != root.path, !path.hasPrefix(root.path + "/"),
      lstat(path, &st) == 0, st.st_mode & S_IFMT == S_IFDIR, st.st_uid == getuid(),
      statfs(path, &vol) == 0, vol.f_flags & UInt32(MNT_LOCAL) != 0
    else { throw Hold("Choose an existing, owned local scratch directory beneath your home.") }
    return st
  }
  static func measure(_ path: String, _ initial: stat) throws -> Int64 {
    let data = try Cleanup.probe("/usr/bin/du", ["-skx", path], timeout: 8)
    let current = try identity(path)
    guard current.st_dev == initial.st_dev, current.st_ino == initial.st_ino,
      let kb = Int64(String(decoding: data, as: UTF8.self).components(separatedBy: "\t")[0]),
      kb >= 0, kb < Int64.max / 1024
    else { throw Hold("Could not verify scratch allocation.") }
    return kb * 1024
  }
  static func begin(_ path: String) throws -> Self {
    let target = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
    let st = try identity(target)
    let record = Self(
      id: UUID(), folder: target, device: st.st_dev, inode: st.st_ino, started: Date(),
      initialBytes: try measure(target, st))
    try record.save()
    return record
  }
  mutating func inspect(finish: Bool) throws -> Int64? {
    if finished != nil { return finalBytes }
    var value: Int64?
    do {
      let st = try Self.identity(folder)
      if st.st_dev != device || st.st_ino != inode {
        observation = "replaced"
      } else {
        value = try Self.measure(folder, st)
      }
    } catch { observation = "unavailable" }
    if finish {
      finalBytes = value
      finished = Date()
      try save()
    }
    return value
  }
}
