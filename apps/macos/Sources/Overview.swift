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
  @Local var hovered: String?
  struct Source: Identifiable {
    let id: String, context: String, amount: Double?, destination: Page, tint: Color
  }
  var sources: [Source] {
    var results = StorageGroup.groups(m.data.rows).map { group in
      let trees = group.id == "Worktrees"
      return Source(
        id: group.id,
        context: "\(group.rows.count) findings"
          + (group.unknown > 0 ? " · \(group.unknown) unknown" : ""), amount: group.size,
        destination: trees ? .trees : .files, tint: trees ? jade : purple)
    }
    results.append(
      Source(
        id: "OrbStack",
        context: space?.virtualDisk == nil ? "Inspect engine" : "Virtual disk · live",
        amount: space?.virtualDisk, destination: .orb, tint: sky))
    return results.sorted { ($0.amount ?? -1) > ($1.amount ?? -1) }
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
    let peak = items.compactMap(\.amount).max() ?? 0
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
            Text(gb(space.capacity) + " capacity · live").font(.callout.monospaced())
              .foregroundStyle(.secondary)
          }
          Button {
            m.go(.atlas)
          } label: {
            GeometryReader { geo in
              ZStack(alignment: .leading) {
                Rectangle().fill(jade.opacity(0.75))
                Rectangle().fill(Neon.highlight.opacity(0.68)).frame(
                  width: geo.size.width * (1 - space.available / space.capacity))
              }.clipShape(RoundedRectangle(cornerRadius: 4))
            }.frame(height: 20)
          }.buttonStyle(.plain).help("Explore folders in Storage atlas").accessibilityLabel(
            "Explore storage")
          HStack {
            Text(gb(space.capacity - space.available) + " used or reserved").foregroundStyle(
              Neon.highlight)
            Spacer()
            Text(gb(space.available) + " available").foregroundStyle(jade)
          }.font(.caption.monospaced())
        }
      }
      Divider()
      HStack {
        Text("Storage sources").font(.title2.bold())
        Spacer()
        jump(.footprint)
        jump(.atlas)
      }
      Text(
        m.data.run == 0
          ? "Scan to measure caches, worktrees and agent data."
          : "Bars compare measured sizes. Sources can overlap and cover only part of the disk."
      ).font(.callout).foregroundStyle(.secondary)
      VStack(spacing: 2) {
        ForEach(items) { item in
          Button {
            m.go(item.destination)
            if item.destination == .files { m.storageScope = item.id }
          } label: {
            HStack(spacing: 14) {
              Image(systemName: item.destination.glyph).foregroundStyle(item.tint).frame(width: 20)
              VStack(alignment: .leading, spacing: 3) {
                Text(item.id).fontWeight(.medium)
                Text(item.context).foregroundStyle(.secondary).font(.caption.monospaced())
              }.frame(width: 178, alignment: .leading)
              GeometryReader { g in
                if let n = item.amount, peak > 0 {
                  RoundedRectangle(cornerRadius: 3).fill(item.tint.opacity(0.84)).frame(
                    width: g.size.width * n / peak)
                }
              }.frame(height: 12)
              Text(gb(item.amount)).font(.body.monospaced()).frame(width: 110, alignment: .trailing)
              Image(systemName: "chevron.right").foregroundStyle(.secondary).font(.caption)
            }.padding(.horizontal, 10).frame(height: 49).contentShape(Rectangle())
          }.buttonStyle(.plain).background(
            hovered == item.id ? Color.white.opacity(0.06) : .clear,
            in: RoundedRectangle(cornerRadius: 8)
          ).focusEdge(hovered == item.id)
            .onHover { over in
              if over { hovered = item.id } else if hovered == item.id { hovered = nil }
            }
        }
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
