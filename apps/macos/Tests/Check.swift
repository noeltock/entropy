import Foundation

@main struct Check {
  @MainActor static func main() throws {
    let m = Store()
    m.load()
    precondition(m.problem.isEmpty, m.problem)
    print(
      "Scan", m.data.run, "history", m.data.times.count, "rows", m.data.rows.count,
      "recommendations", m.data.picks.map(\.ref))
    for r in m.data.rows {
      m.toggle(r)
      precondition(r.locked != m.chosen.contains(r.id))
    }
    precondition(m.selected.allSatisfy { !$0.runtime && !$0.held && $0.size != nil })
    precondition(m.prompt.contains(String(m.data.run)) && m.prompt.contains("Do not delete"))
    precondition(m.selected.allSatisfy { m.prompt.contains($0.ref) })
    precondition(
      m.planCommand == Store.helper + " plan --run " + String(m.data.run) + " "
        + m.selected.map(\.ref).joined(separator: " "))
    precondition(!validRef("E1;echo") && !validRef("E-1") && !validRef("E09") && validRef("E9"))
    let trees = [1.0, 2.0, 4.0, 7.5].enumerated().map { index, size in
      Row(id: String(index), ref: "E" + String(index + 1), key: "wt:sample-\(index)",
        title: "Sample", category: "worktrees", owner: "git", size: size,
        reason: "", detail: "", cost: "", prevent: "", returned: "", paths: ["sample"],
        held: false, rank: nil, bound: nil)
    }
    let rect = CGRect(x: 0, y: 0, width: 830, height: 320)
    let tiles = partition(trees, rect)
    precondition(tiles.count == trees.count)
    let total = trees.reduce(0.0) { $0 + ($1.size ?? 0) }
    for tile in tiles {
      let fraction = tile.rect.width * tile.rect.height / (rect.width * rect.height)
      precondition(abs(fraction - tile.row.size! / total) < 0.00001)
    }
    let weights = Dictionary(
      uniqueKeysWithValues: trees.enumerated().map { ($1.id, Double($0 + 1)) })
    let priv = partition(trees, rect, weights)
    for tile in priv {
      let fraction = tile.rect.width * tile.rect.height / (rect.width * rect.height)
      precondition(abs(fraction - weights[tile.id]! / weights.values.reduce(0, +)) < 0.00001)
    }
    print(
      "Passed selection gates and area calculations", tiles.count, "tree groups", m.selected.count,
      "selectable rows")
    let fm = FileManager.default
    let dir = URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent(
      "build/test-" + UUID().uuidString)
    try fm.createDirectory(at: dir, withIntermediateDirectories: true)
    func measure(_ path: String) -> Int64 {
      path.withCString {
        private_bytes($0, clock_gettime_nsec_np(CLOCK_UPTIME_RAW) + 2_000_000_000)
      }
    }
    precondition(measure(dir.path) == -1)
    try Data().write(to: dir.appendingPathComponent(".git"))
    let file = dir.appendingPathComponent("ordinary")
    try Data(repeating: 54, count: 131072).write(to: file)
    let ordinary = measure(dir.path)
    print("Private bytes for ordinary file", ordinary)
    precondition(ordinary > 0)
    try fm.linkItem(at: file, to: dir.appendingPathComponent("link"))
    precondition(measure(dir.path) == 0)
    try fm.createSymbolicLink(at: dir.appendingPathComponent("symlink"), withDestinationURL: dir)
    precondition(measure(dir.path) == 0)
    precondition(measure(dir.appendingPathComponent("symlink").path) == -1)
    precondition(dir.path.withCString { private_bytes($0, 0) } == -1)
    print("Passed APFS private allocation, hard link, symlink, missing marker and timeout fixtures")
    try Data().write(to: dir.appendingPathComponent("lock"))
    do {
      _ = try Snapshot.read(at: dir)
      fatalError("lock accepted")
    } catch {
      precondition(error.localizedDescription.contains("running"))
    }
    print("Passed concurrent scan rejection")
  }
}
