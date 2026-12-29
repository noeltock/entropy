import Foundation

struct Finding: Codable {
  let name: String, group: String, detail: String
  var gbValue: Double? = nil
  var samples: [Double?] = []
  var links: [String] = []
  var sourceRowID: String? = nil
  var modifiedAt: Int? = nil
  var lastUsedAt: Int? = nil
  var recency: String? {
    if let lastUsedAt, let age = elapsed(lastUsedAt) { return "Last used " + age }
    if let modifiedAt, let age = elapsed(modifiedAt) { return "Modified " + age }
    return nil
  }
}
struct Diagnosis: Codable {
  let scope: String, note: String
  var rows: [Finding]
  var dates: [Int] = []
  var flux: Flux? = nil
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
    var flux: Flux?
    if !growth, let before = Flux.Sample.read(start, host: scan.host),
      let after = Flux.Sample.read(scan.run, host: scan.host)
    {
      flux = Flux(before, after)
    }
    return Diagnosis(
      scope: growth ? "Regrowth" : "Disk changes",
      note: growth
        ? "Up to 28 scans. One scale across visible paths. Gaps mean missing observations."
        : flux?.headline ?? "Free-space comparison unavailable. Showing matched path changes only.",
      rows: rows.sorted { abs($0.gbValue ?? 0) > abs($1.gbValue ?? 0) },
      dates: growth ? dates : [start, scan.run], flux: flux)
  }
}
