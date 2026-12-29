import Foundation

// All effects use the free-space sign. A larger allocation consumes space.
struct Flux: Codable {
  let freeBeforeGB, freeAfterGB: Double
  let swapBeforeGB, swapAfterGB, swapEffectGB: Double?
  let matchedEffectGB, residualGB: Double
  let matchedRoots, excludedKeys: Int
  let includedKeys: [String]

  struct Sample: Decodable {
    struct Stats: Decodable {
      let disk_free_kb: Double
      let swap_total_mb: Double?
      var allocated: Double? {
        // Older scanners also wrote zero when sysctl failed.
        guard let n = swap_total_mb, n > 0 else { return nil }
        return n * 1_048_576 / 1e9
      }
    }
    struct Entry: Decodable {
      let key: String
      let path, included_in: String?
      let count: Int?
      let size_kb: Double?
      var eligible: Bool {
        key.hasPrefix("path:") && count == 1 && included_in == "-" && (size_kb ?? -1) >= 0
          && path?.hasPrefix("/") == true
      }
    }
    let host: String, ts: Int, machine: Stats
    let items, held: [Entry]
    var entries: [String: Entry] {
      Dictionary(grouping: (items + held).filter { $0.key.hasPrefix("path:") }, by: \.key)
        .compactMapValues { $0.count == 1 ? $0.first : nil }
    }
    static func read(_ t: Int, host: String) -> Self? {
      guard let data = try? Data(contentsOf: root.appendingPathComponent("runs/\(t).json")),
        let sample = try? JSONDecoder().decode(Self.self, from: data),
        sample.ts == t, sample.host == host, sample.machine.disk_free_kb >= 0
      else { return nil }
      return sample
    }
  }

  init(_ before: Sample, _ after: Sample) {
    freeBeforeGB = before.machine.disk_free_kb * 1024 / 1e9
    freeAfterGB = after.machine.disk_free_kb * 1024 / 1e9
    swapBeforeGB = before.machine.allocated
    swapAfterGB = after.machine.allocated
    if let a = swapBeforeGB, let b = swapAfterGB {
      swapEffectGB = ((a - b) * 1e9).rounded() / 1e9
    } else {
      swapEffectGB = nil
    }
    let a = before.entries
    let b = after.entries
    var candidates = [(key: String, path: String, effect: Double)]()
    for (key, first) in a {
      guard first.eligible, let last = b[key], last.eligible,
        let path = first.path, path == last.path, let old = first.size_kb, let new = last.size_kb
      else { continue }
      // Compare saved strings only. Never resolve historic paths on today's filesystem.
      let canonical = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.path
        .lowercased()
      candidates.append((key, canonical, (old - new) * 1024 / 1e9))
    }
    var roots = [String]()
    var keys = [String]()
    var amount = 0.0
    for item in candidates.sorted(by: { ($0.path, $0.key) < ($1.path, $1.key) }) {
      guard !roots.contains(where: { item.path == $0 || item.path.hasPrefix($0 + "/") }) else {
        continue
      }
      roots.append(item.path)
      keys.append(item.key)
      amount += item.effect
    }
    includedKeys = keys
    matchedRoots = keys.count
    excludedKeys = Set(a.keys).union(b.keys).count - keys.count
    matchedEffectGB = amount
    residualGB = ((freeAfterGB - freeBeforeGB - (swapEffectGB ?? 0) - amount) * 1e9).rounded() / 1e9
  }
  var headline: String {
    let d = freeAfterGB - freeBeforeGB
    let change =
      d == 0
      ? "Free space held steady." : "Free space \(d<0 ? "fell" : "rose") by \(gb(abs(d),digits:2))."
    guard let swapEffectGB else { return change + " Swap allocation unavailable." }
    if swapEffectGB == 0 { return change + " Swap allocation held steady." }
    return change
      + " Allocated swap \(swapEffectGB<0 ? "grew" : "shrank") by \(gb(abs(swapEffectGB),digits:2))."
  }
}
