import SwiftUI

struct Receipts: View {
  @ObservedObject var m: Store
  @Local var sessions = false
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      Picker("Receipts", selection: $sessions) {
        Text("Cleanup").tag(false)
        Text("Agent sessions").tag(true)
      }.labelsHidden().pickerStyle(.segmented).fixedSize()
      if sessions { SessionReceipts() } else { cleanup }
    }
  }
  var cleanup: some View {
    VStack(alignment: .leading, spacing: 18) {
      if m.receipts.isEmpty {
        ContentUnavailableView(
          "No cleanup receipts yet", systemImage: "clock.arrow.circlepath",
          description: Text("Actions from Entropy and its CLI appear here on this Mac."))
      } else {
        HStack {
          VStack(alignment: .leading, spacing: 5) {
            Text("Cleanup history").font(.title2.bold())
            Text(
              "Trash still uses space. The change during a move includes other activity on this Mac."
            )
            .foregroundStyle(.secondary)
          }
          Spacer()
          Button("Open Trash") { NSWorkspace.shared.open(home.appendingPathComponent(".Trash")) }
        }
        ForEach(m.receipts) { receipt in
          Divider()
          VStack(alignment: .leading, spacing: 9) {
            HStack {
              let moved = receipt.state == "trashed"
              Label(
                moved
                  ? "Moved to Trash"
                  : receipt.state == "failed" ? "Move failed" : "Check Trash and original folder",
                systemImage: moved ? "trash" : "exclamationmark.triangle"
              )
              .font(.headline).foregroundStyle(moved ? jade : amber)
              Spacer()
              Text(receipt.time.formatted(date: .abbreviated, time: .shortened))
                .foregroundStyle(.secondary)
            }
            Text(receipt.path).font(.body.monospacedDigit()).textSelection(.enabled)
            if let target = receipt.destination {
              Text("→ " + target).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
            if let n = receipt.privateBytes {
              Text("APFS private file data · " + gb(Double(n) / 1e9, digits: 2)).font(
                .callout.monospacedDigit())
            }
            if let change = receipt.observedDelta {
              Text("Observed free-space change · " + delta(change)).font(.body.monospacedDigit())
            }
            HStack {
              Text(
                "Run \(String(receipt.run))   ·   \(receipt.ref)   ·   \(gb(Double(receipt.kib)*1024/1e9, digits: 2)) scanned"
              )
              Spacer()
              if let before = receipt.before, let after = receipt.after {
                Text("Free space   \(gb(before, digits: 2)) → \(gb(after, digits: 2))")
              }
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          }
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}

struct SessionReceipts: View {
  @Local var records: [ScratchSession] = []
  @Local var failure = false
  @Local var refresh = 0
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Agent sessions").font(.title2.bold())
        Spacer()
        Button("Refresh") { refresh += 1 }
      }
      Text(
        "Declared scratch folders only. Sizes compare the start and finish of each session. Other processes may have written here too."
      ).foregroundStyle(.secondary)
      if failure {
        Text("Could not read the local session records.").foregroundStyle(amber)
      } else if records.isEmpty {
        Text(
          "Run entropy session begin FOLDER from Terminal to start tracking an existing scratch folder."
        ).font(.callout.monospacedDigit()).textSelection(.enabled)
      } else {
        let top = records.compactMap(\.finalBytes).max() ?? 0
        HStack {
          Text("Declared folder")
          Spacer()
          Text("At finish   ·   Change").font(.callout.monospacedDigit())
        }.foregroundStyle(.secondary)
        ForEach(records) { r in
          Divider()
          HStack {
            VStack(alignment: .leading, spacing: 5) {
              Text(URL(fileURLWithPath: r.folder).lastPathComponent).fontWeight(.medium).lineLimit(
                1
              ).help(r.folder)
              Text(
                r.started.formatted(date: .abbreviated, time: .shortened) + "  ·  "
                  + String(r.id.uuidString.prefix(8))
              ).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }.frame(width: 210, alignment: .leading)
            if let n = r.finalBytes {
              GeometryReader { g in
                RoundedRectangle(cornerRadius: 3).fill(Neon.highlight).frame(
                  width: top > 0 ? g.size.width * Double(n) / Double(top) : 0)
              }.frame(height: 10)
              Text(gb(Double(n) / 1e9, digits: 2)).frame(width: 95, alignment: .trailing)
              Text(delta(Double(n - r.initialBytes) / 1e9)).frame(width: 99, alignment: .trailing)
            } else {
              Spacer()
              Text(
                r.finished == nil
                  ? "Awaiting finish"
                  : r.observation == "replaced" ? "Folder replaced" : "Unmeasured"
              ).foregroundStyle(.secondary)
            }
          }.font(.callout.monospacedDigit()).contextMenu {
            Button("Copy session ID") {
              NSPasteboard.general.clearContents()
              NSPasteboard.general.setString(r.id.uuidString, forType: .string)
            }
          }
        }
      }
    }.task(id: refresh) {
      do {
        records = try await Task.detached(priority: .utility) { try ScratchSession.recent() }.value
        failure = false
      } catch { failure = true }
    }
  }
}
