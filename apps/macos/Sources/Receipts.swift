import SwiftUI

struct Receipts: View {
  @ObservedObject var m: Store
  var body: some View {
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
              "Moving files to Trash keeps them on disk. Scan again to refresh storage estimates."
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
            Text(receipt.path).font(.body.monospaced()).textSelection(.enabled)
            if let target = receipt.destination {
              Text("→ " + target).font(.callout.monospaced()).foregroundStyle(.secondary)
                .textSelection(.enabled)
            }
            HStack {
              Text(
                "Run \(String(receipt.run))   ·   \(receipt.ref)   ·   \(gb(Double(receipt.kib)*1024/1e9, digits: 2)) scanned"
              )
              Spacer()
              if let before = receipt.before, let after = receipt.after {
                Text("Free space   \(gb(before, digits: 2)) → \(gb(after, digits: 2))")
              }
            }.font(.caption.monospaced()).foregroundStyle(.secondary)
          }
        }
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }
}
