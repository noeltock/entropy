import AppKit
import Foundation

typealias Object = [String: Any]
func optional(_ value: Any?) -> Any { value ?? NSNull() }
func bytes(_ gb: Double?) -> Any {
  guard let gb, gb.isFinite, gb >= 0, gb * 1e9 < Double(Int64.max) else { return NSNull() }
  return Int64((gb * 1e9).rounded())
}

@main struct EntropyCLI {
  static let usage = """
    Entropy · local JSON
      entropy scan
      entropy inspect containers | changes [--since RUN] | regrowth
      entropy inspect projects [folder] | atlas [folder]
      entropy status
      entropy session begin FOLDER
      entropy session status ID | finish ID | list
      entropy receipts
      entropy list [--protected | --reviewable] [--run RUN]
      entropy show --run RUN E15
      entropy plan --run RUN E15 [E16 ...]
      entropy check --run RUN E15
      entropy clean --run RUN E15
    Get RUN and current row IDs from status and list. --json is optional.
    Check is read-only. Clean requires a local Mac confirmation and moves one cache to Trash.
    """
  static func emit(_ value: Object, code: Int32 = 0) -> Never {
    var output = value
    output["schema_version"] = 1
    output["ok"] = code == 0
    if output["executed"] == nil { output["executed"] = false }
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
  static func receiptJSON(_ r: Receipt) -> Object {
    [
      "id": r.id, "run": r.run, "row": r.ref, "path": r.path, "state": r.state,
      "time": ISO8601DateFormatter().string(from: r.time), "occupied_bytes": r.kib * 1024,
      "free_before_bytes": bytes(r.before), "free_after_bytes": bytes(r.after),
      "private_bytes": optional(r.privateBytes),
      "observed_free_delta_gb": optional(r.observedDelta),
      "trash_path": optional(r.destination),
    ]
  }
  static func item(_ row: Row, details: Bool = false) -> Object {
    var data: Object = [
      "id": optional(row.ref == "-" ? nil : row.ref), "name": row.title,
      "category": row.category, "protected": row.locked, "cleanup_supported": Cleanup.supports(row),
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
    if args.first == "session" {
      do {
        func summary(_ r: ScratchSession, _ current: Int64?) -> Object {
          let iso = ISO8601DateFormatter()
          return [
            "id": r.id.uuidString, "ownership": "declared", "cleanup_supported": false,
            "started": iso.string(from: r.started),
            "finished": optional(r.finished.map { iso.string(from: $0) }),
            "initial_bytes": r.initialBytes, "observation": r.observation,
            "observed_bytes": optional(current),
            "delta_bytes": optional(current.map { $0 - r.initialBytes }),
          ]
        }
        if args == ["session", "list"] {
          emit([
            "command": "session",
            "sessions": try ScratchSession.recent().map {
              summary($0, $0.finalBytes)
            },
          ])
        }
        guard args.count == 3 else {
          fail("usage", "Use session begin FOLDER, status ID, finish ID or list.")
        }
        if args[1] == "begin" {
          let r = try ScratchSession.begin(args[2])
          emit(["command": "session", "session": summary(r, r.initialBytes)])
        }
        guard ["status", "finish"].contains(args[1]), let id = UUID(uuidString: args[2]) else {
          fail("usage", "Expected status or finish and a session UUID.")
        }
        var r = try ScratchSession.load(id)
        let value = try r.inspect(finish: args[1] == "finish")
        emit(["command": "session", "session": summary(r, value)])
      } catch { fail("unavailable", error.localizedDescription, 3) }
    }
    if args.first == "inspect" {
      do {
        let report: Diagnosis
        var baseline: Int?
        if args.count == 4 && args[1] == "changes" && args[2] == "--since" {
          guard let run = Int(args[3]), run > 0 else { fail("usage", "Use a positive scan ID.") }
          baseline = run
          args.removeLast(2)
        }
        switch Array(args.dropFirst()) {
        case ["containers"]: report = .containers()
        case ["changes"], ["regrowth"]:
          report = try .history(
            Snapshot.read(), growth: args[1] == "regrowth", since: baseline, receipts: Receipt.all()
          )
        default:
          guard (2...3).contains(args.count), ["atlas", "projects"].contains(args[1]) else {
            fail("usage", "See entropy --help.")
          }
          let projects = args[1] == "projects"
          let dir =
            args.count == 3
            ? URL(fileURLWithPath: args[2])
            : home.appendingPathComponent(projects ? "dev" : "Library/Caches")
          report = try .folders(dir, projects: projects)
        }
        emit([
          "command": "inspect",
          "diagnosis": try JSONSerialization.jsonObject(with: JSONEncoder().encode(report)),
        ])
      } catch { fail("unavailable", error.localizedDescription, 3) }
    }
    guard let command = args.first,
      ["status", "list", "show", "plan", "scan", "check", "clean", "receipts"].contains(command)
    else {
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
    if ["status", "scan", "receipts"].contains(command) && (!args.isEmpty || run != nil) {
      fail("usage", "Use entropy status.")
    }
    if command == "list" && !(args.isEmpty || args == ["--protected"] || args == ["--reviewable"]) {
      fail("usage", "Use one optional list filter.")
    }
    if ["show", "plan", "clean", "check"].contains(command) {
      guard run != nil, !args.isEmpty, command == "plan" || args.count == 1,
        Set(args).count == args.count, args.allSatisfy({ validRef($0) })
      else {
        fail("usage", "Specify --run RUN and unique E-number IDs. Show accepts one ID.")
      }
    }
    do {
      if command == "receipts" {
        emit(["command": command, "receipts": try Receipt.all().map(receiptJSON)])
      }
      let report = command == "scan" ? try runScanner() : nil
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
      case "clean", "check":
        do {
          let ticket = try Cleanup.prepare(run: scan.run, ref: args[0])
          out["private_bytes"] = optional(ticket.privateBytes)
          out["preview"] = ticket.description
          out["requires_approval"] = true
          out["item"] = item(scan.rows.first { $0.ref == args[0] }!, details: true)
          if command == "clean" {
            let app = NSApplication.shared
            app.setActivationPolicy(.accessory)
            guard ticket.confirm() else { fail("cancelled", "No changes made.", 6) }
            let receipt = try Cleanup.apply(ticket)
            out["receipt"] = receiptJSON(receipt)
            out["executed"] = true
            out["requires_approval"] = false
          }
        } catch { fail("held", error.localizedDescription, 5) }
      case "status", "scan":
        if let report { out["report"] = report }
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
