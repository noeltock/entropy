import Foundation

struct Finding: Codable {
  let name: String, group: String, detail: String
  var gbValue: Double? = nil
  var samples: [Double?] = []
  var links: [String] = []
}
struct Diagnosis: Codable {
  let scope: String, note: String
  var rows: [Finding]
  var dates: [Int] = []
  struct Machine: Decodable {
    struct Stats: Decodable { let disk_free_kb: Double }
    let host: String, ts: Int, machine: Stats
  }
  static func free(_ t: Int, host: String) -> Double? {
    guard let data = try? Data(contentsOf: root.appendingPathComponent("runs/\(t).json")),
      let r = try? JSONDecoder().decode(Machine.self, from: data), r.ts == t, r.host == host,
      r.machine.disk_free_kb >= 0
    else { return nil }
    return r.machine.disk_free_kb * 1024 / 1e9
  }
  static func history(_ scan: Snapshot, growth: Bool, since: Int? = nil, receipts: [Receipt]) throws
    -> Diagnosis
  {
    let dates = Array(scan.times.suffix(28))
    guard let start = since ?? dates.dropLast().last, scan.times.contains(start), start < scan.run
    else { throw Hold("Choose two completed scans on this Mac to compare.") }
    var rows = [Finding]()
    for (key, series) in scan.values {
      guard let last = series[scan.run], last.isFinite else { continue }
      let name =
        scan.rows.first { $0.key == key }?.title
        ?? String(key.dropFirst(5)).replacingOccurrences(of: "-", with: " ")
      if growth {
        let samples = dates.map { series[$0] }
        let receipt = receipts.first { r in
          r.state == "trashed" && r.time.timeIntervalSince1970 < Double(scan.run)
            && Cleanup.locations[key]?.contains(where: {
              home.appendingPathComponent($0).path == r.path
            }) == true
        }
        let pairs = zip(dates, samples).compactMap { t, v in v.map { (t, $0) } }
        guard let low = pairs.min(by: { $0.1 < $1.1 }), pairs.count > 1 else { continue }
        let gain = last - low.1
        if let r = receipt, last > 0 {
          rows.append(
            Finding(
              name: name, group: "Seen after Trash · current size",
              detail: "Folder seen again after the move on "
                + dateText(Int(r.time.timeIntervalSince1970))
                + ". It may have been restored or rebuilt.", gbValue: last, samples: samples))
        } else if gain > 0.001 {
          rows.append(
            Finding(
              name: name, group: "From observed low",
              detail: "Lowest observation " + gb(low.1) + " on " + dateText(low.0) + ". Now "
                + gb(last) + ". No confirmed cleanup in this interval.", gbValue: gain,
              samples: samples))
        }
      } else if let old = series[start] {
        let change = last - old
        if abs(change) > 0.000001 {
          rows.append(
            Finding(
              name: name, group: change > 0 ? "Grew" : "Shrank",
              detail: gb(old, digits: 2) + " → " + gb(last, digits: 2), gbValue: change))
        }
      }
    }
    var summary = "Free-space comparison unavailable."
    if !growth, let before = free(start, host: scan.host), let after = scan.free {
      summary =
        "Free disk  " + gb(before) + " → " + gb(after) + "   (" + delta(after - before) + ")"
    }
    return Diagnosis(
      scope: growth ? "Regrowth" : "Disk changes",
      note: growth
        ? "Up to 28 scans. One scale across visible paths. Gaps mean missing observations."
        : summary
          + "   Matching paths only. Sizes can overlap and do not explain every change in free space.",
      rows: rows.sorted { abs($0.gbValue ?? 0) > abs($1.gbValue ?? 0) },
      dates: growth ? dates : [start, scan.run])
  }
}
