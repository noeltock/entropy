import SwiftUI

struct MacSpace {
  let capacity: Double, available: Double, virtualDisk: Double?
  static func read() -> Self? {
    var s = statfs()
    guard statfs(home.path, &s) == 0, s.f_blocks > 0, s.f_bavail <= s.f_blocks else { return nil }
    let unit = Double(s.f_bsize) / 1e9
    return Self(
      capacity: Double(s.f_blocks) * unit, available: Double(s.f_bavail) * unit,
      virtualDisk: Diagnosis.virtualDisk()?.gbValue)
  }
}

struct Overview: View {
  @ObservedObject var m: Store
  @Local var space: MacSpace? = nil
  func open(_ group: String) {
    switch group {
    case "OrbStack": m.go(.orb)
    case "Worktrees": m.go(.trees)
    default:
      m.go(.files)
      m.storageScope = group
    }
  }
  var sources: [Finding] {
    let age = elapsed(m.data.run).map { "Scan · " + $0 } ?? "Saved scan"
    var entries = StorageGroup.groups(m.data.rows).flatMap { group in
      group.rows.compactMap { r -> Finding? in
        guard r.includedIn == nil, (r.size ?? 0) > 0 else { return nil }
        return Finding(
          name: r.title, group: group.id, detail: age, gbValue: r.size, sourceRowID: r.id,
          modifiedAt: r.modifiedAt)
      }
    }
    if let size = space?.virtualDisk, size > 0 {
      entries.append(
        Finding(name: "Virtual disk", group: "OrbStack", detail: "Live", gbValue: size))
    }
    return entries.sorted { ($0.gbValue ?? 0) > ($1.gbValue ?? 0) }
  }
  func jump(_ p: Page) -> some View {
    Button {
      m.go(p)
    } label: {
      Label(p.rawValue, systemImage: p.glyph).font(.callout.weight(.medium))
    }.buttonStyle(.link).tint(Neon.highlight)
  }
  var body: some View {
    let items = sources
    let total = items.compactMap(\.gbValue).reduce(0, +)
    VStack(alignment: .leading, spacing: 17) {
      HStack {
        Text("This Mac").font(.largeTitle.bold())
        Spacer()
        if let age = elapsed(m.data.run) {
          Text("Scanned " + age).font(.callout.monospaced()).foregroundStyle(.secondary).help(
            dateText(m.data.run))
        }
        Button("Scan Mac…") { m.confirming = true }.disabled(m.working || m.measuring)
      }
      if let space {
        VStack(alignment: .leading, spacing: 9) {
          HStack(alignment: .firstTextBaseline) {
            Text(gb(space.available)).font(.system(size: 30, weight: .medium, design: .monospaced))
            Text("available").foregroundStyle(.secondary)
            Spacer()
            Text(
              gb(space.capacity - space.available) + " used or reserved · " + gb(space.capacity)
                + " capacity · live"
            ).font(.callout.monospaced())
              .foregroundStyle(.secondary)
          }
        }
      }
      Divider()
      HStack {
        Text("Storage sources").font(.title2.bold())
        Spacer()
        jump(.footprint)
        jump(.atlas)
      }
      if !items.isEmpty {
        Text(
          "Block area compares measured items. Some overlap and some disk usage is unmeasured."
        ).font(.callout).foregroundStyle(.secondary)
        Strata(rows: items, ids: Array(items.indices), selected: 0, total: total, homeView: true) {
          index in
          open(items[index].group)
          m.sourceRowID = items[index].sourceRowID
        }
      }
      if m.data.run == 0 {
        Text("Scan to add caches, worktrees and agent data.").foregroundStyle(.secondary)
      }
      let missing = StorageGroup.groups(m.data.rows).filter {
        $0.unknown > 0 || ($0.size ?? 0) == 0
      }
      if !missing.isEmpty || space?.virtualDisk == nil {
        HStack {
          Text("Outside the chart").foregroundStyle(.secondary)
          ForEach(missing) { item in
            Button(item.id + (item.unknown > 0 ? " (\(item.unknown) unknown)" : "")) {
              open(item.id)
            }.buttonStyle(.link)
          }
          if space?.virtualDisk == nil { jump(.orb) }
        }.font(.caption)
      }
      Divider()
      HStack(spacing: 18) {
        Text("Activity").font(.headline)
        Spacer()
        jump(.changes)
        jump(.growth)
        jump(.regrowth)
        jump(.process)
      }
      HStack(spacing: 18) {
        Text("Cleanup").font(.headline)
        Spacer()
        jump(.review)
        jump(.held)
        jump(.receipts)
      }
    }.task(id: m.data.run) {
      while !Task.isCancelled {
        space = MacSpace.read()
        try? await Task.sleep(for: .seconds(30))
      }
    }
  }
}
