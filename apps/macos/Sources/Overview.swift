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
  @Local private var pointed: String?
  @Environment(\.accessibilityReduceMotion) private var reduced

  func identity(_ item: Finding) -> String { item.sourceRowID ?? item.group }
  func drill(_ item: Finding) {
    let rows = sources
    let groups = StrataColumn.grouped(rows, ids: Array(rows.indices))
    let total = groups.reduce(0.0) { $0 + $1.amount }
    open(item.group)
    if let index = groups.firstIndex(where: { $0.name == item.group }), total > 0 {
      let leading = groups.prefix(index).reduce(0.0) { $0 + $1.amount }
      m.chartOrigin = UnitPoint(x: (leading + groups[index].amount / 2) / total, y: 0.45)
    }
    m.sourceRowID = item.sourceRowID
  }
  func inspector(_ item: Finding, total: Double) -> some View {
    let row = m.data.rows.first { $0.id == item.sourceRowID }
    return VStack(alignment: .leading, spacing: 10) {
      Image(systemName: row?.glyph ?? "shippingbox").font(.title).foregroundStyle(jade)
      Text(item.name).font(.title2.weight(.semibold)).lineLimit(3).truncationMode(.middle)
      Text(gb(item.gbValue)).font(.title3.monospacedDigit())
      if let age = item.recency { Text(age).foregroundStyle(.secondary) }
      Text(
        ((item.gbValue ?? 0) / total).formatted(.percent.precision(.fractionLength(1)))
          + " of chart"
      )
      .foregroundStyle(.secondary)
      Divider()
      Text(item.group).font(.headline)
      Text(row?.why ?? "Allocated on this Mac. Guest layers and volumes can share storage.")
        .font(.callout).foregroundStyle(.secondary).lineLimit(5)
      Spacer(minLength: 8)
      if let row {
        CleanButton(m: m, row: row)
        Button("Inspect…") { m.detail = row }
      }
      Button("Open " + item.group) { drill(item) }.lineLimit(1)
    }.buttonStyle(.bordered).controlSize(.large).frame(width: 176, alignment: .leading)
  }
  var body: some View {
    let items = sources
    let total = items.compactMap(\.gbValue).reduce(0, +)
    let index = items.firstIndex { identity($0) == pointed } ?? 0
    VStack(alignment: .leading, spacing: 18) {
      HStack(alignment: .firstTextBaseline) {
        Text("This Mac").font(.title.bold())
        Spacer()
        if let space {
          Text(gb(space.available)).font(.title.weight(.semibold)).monospacedDigit()
          Text("free of " + gb(space.capacity)).foregroundStyle(.secondary)
        }
      }
      HStack {
        if let age = elapsed(m.data.run) {
          Text("Scanned " + age).foregroundStyle(.secondary).help(dateText(m.data.run))
        }
        Spacer()
        jump(.changes)
        jump(.footprint)
        jump(.atlas)
        Button {
          m.go(.review)
        } label: {
          Label("Clean up", systemImage: "bolt.fill")
        }.buttonStyle(.borderedProminent).tint(Neon.accent).disabled(m.data.run == 0)
      }
      if !items.isEmpty {
        HStack(alignment: .top, spacing: 16) {
          Strata(
            rows: items, ids: Array(items.indices), selected: index, total: total, homeView: true,
            preview: { pointed = identity(items[$0]) }
          ) { drill(items[$0]) }
          Divider()
          inspector(items[index], total: total)
        }.fixedSize(horizontal: false, vertical: true)
          .animation(reduced ? nil : .easeInOut(duration: 0.24), value: items.map(identity))
        Text("Measured sources may overlap. Free space is read separately from macOS.")
          .font(.caption).foregroundStyle(.secondary)
      }
      if m.data.run == 0 {
        Button(m.working ? "Scanning…" : "Scan Mac…") { m.confirming = true }
          .disabled(m.working || m.measuring).controlSize(.large)
      }
      let missing = StorageGroup.groups(m.data.rows).filter {
        $0.unknown > 0 || ($0.size ?? 0) == 0
      }
      if !missing.isEmpty || space?.virtualDisk == nil {
        Menu("Outside the chart") {
          ForEach(missing) { item in Button(item.id) { open(item.id) } }
          if space?.virtualDisk == nil { Button("OrbStack") { open("OrbStack") } }
        }.fixedSize()
      }
    }.task(id: m.data.run) {
      while !Task.isCancelled {
        space = MacSpace.read()
        try? await Task.sleep(for: .seconds(30))
      }
    }.onChange(of: m.receipts.count) { space = MacSpace.read() }
  }
}
