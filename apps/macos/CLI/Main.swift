import Foundation

typealias Object = [String: Any]
func optional(_ value: Any?) -> Any { value ?? NSNull() }
func bytes(_ gb: Double?) -> Any {
  guard let gb, gb.isFinite, gb >= 0, gb * 1e9 < Double(Int64.max) else { return NSNull() }
  return Int64((gb * 1e9).rounded())
}

@main struct EntropyCLI {
  static let usage = """
    Entropy · local read-only JSON
      entropy status
      entropy list [--protected | --reviewable] [--run RUN]
      entropy show --run RUN E15
      entropy plan --run RUN E15 [E16 ...]
    Get RUN and current row IDs from status and list. --json is optional.
    Plans are requests for human review. No command executes a cleanup.
    """
  static func emit(_ value: Object, code: Int32 = 0) -> Never {
    var output = value
    output["schema_version"] = 1
    output["ok"] = code == 0
    output["executed"] = false
    if let json = try? JSONSerialization.data(
      withJSONObject: output, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    {
      print(String(decoding: json, as: UTF8.self))
      exit(code)
    }
    print(#"{"schema_version":1,"ok":false,"error":"invalid_data","executed":false}"#)
    exit(3)
  }
  static func fail(_ reason: String, _ message: String, _ code: Int32 = 2) -> Never {
    emit(["error": reason, "message": message], code: code)
  }
  static func item(_ row: Row, details: Bool = false) -> Object {
    var data: Object = [
      "id": optional(row.ref == "-" ? nil : row.ref), "name": row.title,
      "category": row.category, "protected": row.locked,
      "recommended": row.rank != nil && !row.locked,
      "reason": row.why, "recovery_upper_bound_bytes": bytes(row.locked ? nil : row.bound),
    ]
    if row.runtime {
      data["memory_bytes"] = bytes(row.key.hasPrefix("proc:") ? row.size : nil)
    } else {
      data["occupied_bytes"] = bytes(row.size)
    }
    if details {
      data["owner"] = row.owner
      data["paths"] = row.paths
      data["evidence"] = row.detail
      data["removal_cost"] = row.cost
      data["prevention"] = row.prevent
      data["regrowth"] = row.returned
    }
    return data
  }
  @MainActor static func main() {
    var args = Array(CommandLine.arguments.dropFirst())
    if args.isEmpty || args == ["--help"] || args == ["help"] || args == ["-h"] {
      print(usage)
      return
    }
    if let i = args.firstIndex(of: "--json") { args.remove(at: i) }
    guard let command = args.first, ["status", "list", "show", "plan"].contains(command) else {
      fail("usage", "Unknown command. See entropy --help.")
    }
    args.removeFirst()
    var run: Int?
    if let i = args.firstIndex(of: "--run") {
      guard i + 1 < args.count, let n = Int(args[i + 1]), n > 0, String(n) == args[i + 1] else {
        fail("usage", "Expected a positive scan ID after --run.")
      }
      run = n
      args.removeSubrange(i...i + 1)
    }
    if command == "status" && (!args.isEmpty || run != nil) { fail("usage", "Use entropy status.") }
    if command == "list" && !(args.isEmpty || args == ["--protected"] || args == ["--reviewable"]) {
      fail("usage", "Use one optional list filter.")
    }
    if command == "show" || command == "plan" {
      guard run != nil, !args.isEmpty, command != "show" || args.count == 1,
        Set(args).count == args.count, args.allSatisfy({ validRef($0) })
      else {
        fail("usage", "Specify --run RUN and unique E-number IDs. Show accepts one ID.")
      }
    }
    do {
      let scan = try Snapshot.read()
      if let run, run != scan.run {
        fail("stale_run", "The saved scan changed. Read status and list again.", 4)
      }
      var out: Object = [
        "command": command, "run": scan.run,
        "captured_at": ISO8601DateFormatter().string(
          from: Date(timeIntervalSince1970: Double(scan.run))), "source": "saved_scan",
      ]
      switch command {
      case "status":
        out["free_now_bytes"] = bytes(currentFree())
        out["free_at_scan_bytes"] = bytes(scan.free)
        out["history_count"] = scan.times.count
        out["reviewable_count"] = scan.rows.filter { !$0.locked }.count
        out["protected_count"] = scan.rows.filter(\.locked).count
        out["recommendations"] = scan.picks.map { item($0) }
        out["previous_run"] = optional(scan.times.dropLast().last)
        out["growth"] = scan.changes.filter { $0.1 > 0 }.prefix(5).map {
          ["source": $0.0, "increase_bytes": bytes($0.1)] as Object
        }
      case "list":
        out["items"] = scan.rows.filter {
          args.isEmpty || $0.locked == (args.first == "--protected")
        }.map { item($0) }
      default:
        let rows: [Row] = args.map { ref in
          let matches = scan.rows.filter { $0.ref == ref }
          guard matches.count == 1, let row = matches.first else {
            fail("unknown_id", "No unique match for \(ref).", 4)
          }
          return row
        }
        if command == "show" {
          out["item"] = item(rows[0], details: true)
        } else {
          let store = Store()
          store.data = scan
          for r in rows {
            guard !r.locked else { fail("protected", "\(r.ref) cannot enter a review plan.", 5) }
            guard !r.paths.isEmpty else {
              fail("missing_evidence", "\(r.ref) has no saved target paths.", 5)
            }
            store.toggle(r)
          }
          guard store.selected.count == rows.count else {
            fail("invalid_selection", "Selection rejected.", 5)
          }
          out["items"] = store.selected.map { item($0, details: true) }
          out["review_request"] = store.prompt
          out["requires_approval"] = true
          out["requires_live_recheck"] = true
        }
      }
      emit(out)
    } catch { fail("scan_unavailable", error.localizedDescription, 3) }
  }
}
