import Foundation

@main struct Check {
  @MainActor static func main() throws {
    func point(_ t: Int, _ free: Double, _ swap: Double?, _ size: Double) -> Flux.Sample {
      let items = [
        Flux.Sample.Entry(key: "path:root", path: "/demo", included_in: "-", count: 1, size_kb: size),
        .init(key: "path:child", path: "/demo/bin", included_in: "-", count: 1, size_kb: size),
        .init(key: "path:partial", path: "/other", included_in: "-", count: 1, size_kb: t == 1 ? -1 : 88),
        .init(key: "path:moved", path: "/v\(t)", included_in: "-", count: 1, size_kb: size)
      ]
      return .init(host: "fixture", ts: t, machine: .init(disk_free_kb: free, swap_total_mb: swap),
                   items: items, held: [])
    }
    let earlier = point(1, 10000, 1, 100)
    let later = point(2, 5000, 3, 1100)
    let bridge = Flux(earlier, later)
    precondition(bridge.includedKeys == ["path:root"] && bridge.excludedKeys == 3)
    precondition(bridge.swapEffectGB == -2097152 / 1e9 && bridge.matchedEffectGB == -1024000 / 1e9)
    precondition(abs(bridge.residualGB + 1952 * 1024 / 1e9) < 1e-12)
    let reverse = Flux(later, earlier)
    precondition(reverse.residualGB == -bridge.residualGB)
    let missing = Flux(earlier, point(2, 10000, 0, 200))
    precondition(missing.swapEffectGB == nil && missing.residualGB == -missing.matchedEffectGB)
    let history = Snapshot(run: 3, times: [1, 2, 3], values: [
      "path:cache": [1: 1, 3: 4], "path:build": [1: 6, 2: 5, 3: 1], "path:new": [3: 7]
    ])
    let change = try Diagnosis.history(history, growth: false, receipts: [])
    precondition(change.rows.map(\.gbValue) == [-4])
    let growth = try Diagnosis.history(history, growth: true, receipts: [])
    precondition(growth.rows.count == 1 && growth.rows.first?.samples == [1, nil, 4])
    precondition(growth.rows.first?.gbValue == 3)
    precondition((try? Diagnosis.history(Snapshot(), growth: true, receipts: [])) == nil)
    let engine = try Diagnosis.engine(Data(#"""
      {"Containers":[],"Images":[{"Size":5000000000,"SharedSize":4000000000},
      {"Size":1000,"SharedSize":-1}],"Volumes":[{"Name":"data","UsageData":{"Size":2000000000,"RefCount":0}}],
      "BuildCache":[{"Shared":true,"Size":2000000000}]}
      """#.utf8), hostRows: [])
    precondition(engine.rows.map(\.gbValue) == [2,1,nil])
    #if ENTROPY_FIXTURE
    let demo = home.appendingPathComponent("demo")
    let fixtureManager = FileManager.default
    for name in [".git","build"] {
      try fixtureManager.createDirectory(at: demo.appendingPathComponent(name), withIntermediateDirectories:true)
    }
    try Data("abc".utf8).write(to:demo.appendingPathComponent("sample"))
    try fixtureManager.createSymbolicLink(at:demo.appendingPathComponent("alias"),withDestinationURL:home)
    let atlas = try Diagnosis.folders(demo,projects:false)
    precondition(Set(atlas.rows.map(\.name)) == [".git","build","sample"])
    let project = try Diagnosis.folders(demo,projects:true)
    precondition(project.rows.count == 2 && project.rows.allSatisfy { $0.gbValue != nil })
    precondition((try? Diagnosis.folders(home.deletingLastPathComponent(),projects:false)) == nil)
    #endif
    let partial = try Diagnosis.engine(Data(#"""
    {"LayersSize":6000000000,"Containers":[],"Images":[{"Size":100,"SharedSize":150},
     {"Size":5000000000,"SharedSize":2000000000}]}
    """#.utf8),hostRows:[])
    precondition(partial.rows.compactMap(\.gbValue).reduce(0,+) == 6)
    precondition(partial.rows.contains { $0.name == "Shared or unassigned layers" && $0.gbValue == 3 })
    precondition(partial.rows.last?.gbValue == nil)
    let combined = try Diagnosis.engine(Data(#"""
    {"LayersSize":6000000000,"Containers":[{"Names":["/web"],"SizeRw":500000000}],
     "Images":[{"Size":5000000000,"SharedSize":2000000000},{"Size":3000000000,"SharedSize":2000000000}],
     "Volumes":[{"Name":"store","UsageData":{"Size":8000000000}}],
     "BuildCache":[{"Shared":true,"Size":2000000000},{"Shared":false,"Size":1000000000}]}
    """#.utf8), hostRows:[Finding(name:"Disk",group:"On Mac",detail:"",gbValue:40)])
    let guest = combined.rows.filter{$0.engineKind != "On Mac"}.map(\.byEngineKind)
    let parts = StrataColumn.grouped(guest,ids:Array(guest.indices))
    precondition(parts.map(\.name) == ["Volumes","Images","Build cache","Containers"])
    precondition(parts.map(\.amount) == [8,6,1,0.5])
    var sample = (1...9).map { Finding(name: "cache", group: String($0), detail: "", gbValue: Double($0)) }
    sample.append(Finding(name: "build", group: "1", detail: "", gbValue: 12))
    sample.append(Finding(name: "unknown", group: "1", detail: ""))
    let groups = StrataColumn.grouped(sample, ids: Array(sample.indices))
    precondition(groups.count == 6 && groups.first?.amount == 13 && groups.last?.items.count == 4)
    precondition(groups.first?.items == [9,0])
    let cells = StrataColumn.layout(groups, rows: sample, size: CGSize(width: 900, height: 300))
    precondition(Set(cells.map(\.index)) == Set(0..<10))
    for cell in cells {
      let share = cell.rect.width * cell.rect.height / 270000
      precondition(abs(share - sample[cell.index].gbValue! / 57) < 1e-9)
    }
    let m = Store()
    m.load()
    precondition(m.page == .overview)
    m.go(.files)
    m.storageScope="Caches"
    m.explore(home.path)
    precondition(m.page == .atlas && m.atlasOrigin?.folder.path == home.path)
    m.backToSource()
    precondition(m.page == .files && m.storageScope == "Caches" && m.atlasOrigin == nil)
    m.go(.overview)
    precondition(m.storageScope == nil)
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
    precondition(elapsed(100,now:604900)=="7d ago" && elapsed(101,now:100)==nil)
    var subset=trees
    subset[1].includedIn = subset[0].key
    precondition(StorageGroup.groups(subset).first?.size == 12.5)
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
