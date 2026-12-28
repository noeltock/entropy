import SwiftUI

struct Inspector: View {
  @ObservedObject var m: Store
  let page: Page
  @Local var result: Diagnosis?
  @Local var folder: URL?
  @Local var start = 0
  @Local var refresh = 0
  @Local var failure = ""
  @Local var filter = ""
  var history: Bool { page == .regrowth || page == .changes }
  var disk: Bool { page == .atlas || page == .footprint }
  var base: URL { folder ?? home.appendingPathComponent(page == .atlas ? "Library/Caches" : "dev") }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(page.rawValue).font(.largeTitle.bold())
        Spacer()
        if page == .changes {
          Picker("Since", selection: $start) {
            Text("Previous scan").tag(0)
            ForEach(Array(m.data.times.dropLast().reversed()), id: \.self) { t in
              Text(dateText(t, "d MMM yyyy HH:mm:ss")).tag(t)
            }
          }.fixedSize()
        }
        if disk {
          if page == .atlas && base.path != home.path {
            Button {
              folder = base.deletingLastPathComponent()
              filter = ""
              refresh += 1
            } label: {
              Image(systemName: "arrow.up")
            }.help("Parent folder")
          }
          Button("Choose folder…") {
            let p = NSOpenPanel()
            p.canChooseDirectories = true
            p.canChooseFiles = false
            p.directoryURL = base
            if p.runModal() == .OK {
              folder = p.url
              refresh += 1
            }
          }
        }
        Button {
          refresh += 1
        } label: {
          Image(systemName: "arrow.clockwise")
        }.help("Refresh inspection")
      }
      if !failure.isEmpty {
        Notice(title: "Inspection unavailable", message: failure) { EmptyView() }
      } else if let result {
        TextField("Filter names, sources and links", text: $filter).textFieldStyle(.roundedBorder)
        DiagnosticPlot(
          report: result, page: page, filter: filter,
          open: { path in
            if page == .atlas {
              folder = URL(fileURLWithPath: path)
              filter = ""
              refresh += 1
            } else {
              NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
          }
        ).id(refresh)
      } else {
        HStack {
          ProgressView().controlSize(.small)
          Text(page == .orb ? "Checking local engine and storage…" : "Reading local metadata…")
            .foregroundStyle(.secondary)
        }
      }
    }.task(id: "\(refresh)-\(start)-\(m.data.run)") {
      failure = ""
      result = nil
      let scan = m.data
      let receipts = m.receipts
      let path = base
      let since = start
      let kind = page
      let job = Task.detached(priority: .utility) { () throws -> Diagnosis in
        switch kind {
        case .orb: return .containers()
        case .atlas, .footprint: return try .folders(path, projects: kind == .footprint)
        default:
          return try .history(
            scan, growth: kind == .regrowth, since: since == 0 ? nil : since, receipts: receipts)
        }
      }
      do {
        let data = try await withTaskCancellationHandler(
          operation: { try await job.value }, onCancel: { job.cancel() })
        if !Task.isCancelled { result = data }
      } catch { if !Task.isCancelled { failure = error.localizedDescription } }
    }
  }
}

struct DiagnosticPlot: View {
  let report: Diagnosis, page: Page
  var filter = ""
  var open: (String) -> Void = { _ in }
  @Local var focus: Int?
  @Local var link = ""
  @Local var byName = false
  func linkColor(_ key: String) -> Color {
    key.hasPrefix("volume:") ? amber : key.hasPrefix("bind:") ? sky : purple
  }
  var ids: [Int] {
    report.rows.indices.filter { i in
      let r = report.rows[i]
      return (link.isEmpty || r.links.contains(link))
        && (filter.isEmpty
          || ([r.name, r.group, r.detail] + r.links).joined(separator: " ")
            .localizedCaseInsensitiveContains(filter))
    }
  }
  var body: some View {
    let list =
      byName
      ? ids.sorted {
        report.rows[$0].name.localizedStandardCompare(report.rows[$1].name) == .orderedAscending
      } : ids
    let maxSize =
      page == .regrowth
      ? (list.flatMap { report.rows[$0].samples.compactMap { $0 } }.max() ?? 1)
      : (list.map { abs(report.rows[$0].gbValue ?? 0) }.max() ?? 1)
    let pick =
      focus.flatMap { list.contains($0) ? $0 : nil }
      ?? (page == .orb ? list.first(where: { !report.rows[$0].links.isEmpty }) : nil) ?? list.first
    VStack(alignment: .leading, spacing: 14) {
      Text(report.note).foregroundStyle(.secondary).textSelection(.enabled)
      HStack {
        Text("\(list.count) results").fontWeight(.semibold)
        Picker("Sort", selection: $byName) {
          Text(page == .orb ? "Engine" : "Magnitude").tag(false)
          Text("Name").tag(true)
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
        Spacer()
        if !link.isEmpty {
          Button("All resources") {
            link = ""
            focus = nil
          }
        }
        if let first = report.dates.first, let last = report.dates.last {
          Text(dateText(first) + "  →  " + dateText(last)).font(.callout.monospaced())
            .foregroundStyle(.secondary)
        }
      }
      if let pick {
        let r = report.rows[pick]
        if page == .atlas {
          Text("Largest 32 measured directories · area by allocation").font(.caption)
            .foregroundStyle(.secondary)
          atlas(list.sorted { (report.rows[$0].gbValue ?? 0) > (report.rows[$1].gbValue ?? 0) })
        }
        if page == .orb && !r.links.isEmpty {
          connections(r)
          Text(
            "Choose an image or mount to see matching containers. Volume contents stay protected."
          ).font(.callout).foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text(r.name).font(.headline).lineLimit(2)
            Spacer()
            Text(r.group).foregroundStyle(Neon.highlight).font(.callout.monospaced())
          }
          if page == .footprint {
            let items = report.rows.filter { $0.group == r.group }
            let measured = items.compactMap { $0.gbValue }
            Text(
              "\(r.group)  ·  \(gb(measured.reduce(0,+))) across \(measured.count) of \(items.count) folders measured"
            ).font(.callout.monospaced())
          }
          Text(r.detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
          if page == .atlas || page == .footprint {
            Button(page == .atlas ? "Explore directory →" : "Reveal in Finder") { open(r.detail) }
              .buttonStyle(.link)
          }
        }.padding(14).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        HStack(spacing: 12) {
          Text(page == .orb ? "Resource" : "Source").frame(width: 210, alignment: .leading)
          Text(
            page == .orb
              ? "Reference or estimate"
              : page == .changes
                ? "← Shrank      ·      Grew →"
                : page == .regrowth
                  ? "Low ○    Latest ●     0 – " + gb(maxSize) : "0 – " + gb(maxSize)
          ).frame(maxWidth: .infinity, alignment: page == .changes ? .center : .leading)
          Text(
            page == .regrowth
              ? "Increase" : page == .changes ? "Change" : page == .orb ? "Scope" : "Allocated"
          ).frame(width: 110, alignment: .trailing)
        }.font(.caption.monospaced()).foregroundStyle(.secondary).padding(.horizontal, 12)
        Divider()
        LazyVStack(spacing: 2) {
          ForEach(list, id: \.self) { i in
            let row = report.rows[i]
            Button {
              focus = i
            } label: {
              HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                  Text(row.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                  if page == .footprint || page == .orb || page == .regrowth {
                    Text(row.group).font(.caption.monospaced()).foregroundStyle(.secondary)
                      .lineLimit(
                        1)
                  }
                }.frame(width: 210, alignment: .leading)
                chart(row, maxSize, i)
                Text(metric(row)).font(.callout.monospaced()).frame(
                  width: 110, alignment: .trailing)
              }.padding(.horizontal, 12).frame(height: page == .changes || page == .atlas ? 36 : 49)
                .contentShape(Rectangle())
            }.buttonStyle(.plain).background(
              pick == i ? purple.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 9))
          }
        }
      } else {
        ContentUnavailableView(
          "No matching observations", systemImage: "magnifyingglass",
          description: Text("Try a different scope or collect another scan."))
      }
    }
  }
  func metric(_ r: Finding) -> String {
    if page == .orb && r.gbValue == nil {
      return r.links.isEmpty
        ? "Engine" : String(r.detail.split(separator: " ").first ?? "Container")
    }
    if page == .changes, let n = r.gbValue { return delta(n) }
    return gb(r.gbValue)
  }
  @ViewBuilder func chart(_ row: Finding, _ peak: Double, _ i: Int) -> some View {
    if page == .orb {
      Text(row.links.first ?? row.detail).font(.callout.monospaced()).foregroundStyle(.secondary)
        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
    } else {
      Canvas { ctx, s in
        let c = purple
        if page == .regrowth {
          let top = max(0.001, peak)
          let step = (s.width - 10) / CGFloat(max(1, row.samples.count - 1))
          var previous: CGPoint?
          let low = row.samples.compactMap { $0 }.min()
          for (j, n) in row.samples.enumerated() {
            guard let n else {
              previous = nil
              continue
            }
            let pt = CGPoint(x: 5 + CGFloat(j) * step, y: s.height - 4 - (s.height - 8) * n / top)
            if let prior = previous {
              var path = Path()
              path.move(to: prior)
              path.addLine(to: pt)
              ctx.stroke(path, with: .color(c), lineWidth: 1.5)
            }
            let latest = j == row.samples.count - 1
            let radius: CGFloat = latest || n == low ? 3 : 1
            let mark = Path(
              ellipseIn: CGRect(
                x: pt.x - radius, y: pt.y - radius, width: 2 * radius, height: 2 * radius))
            ctx.fill(mark, with: .color(latest ? jade : n == low ? Neon.base : c))
            if n == low && !latest { ctx.stroke(mark, with: .color(c)) }
            previous = pt
          }
        } else if let v = row.gbValue {
          let half = page == .changes
          let w = s.width * (half ? 0.5 : 1)
          let a = max(1, w * abs(v) / max(0.000001, peak))
          if half {
            ctx.fill(Path(CGRect(x: w, y: 0, width: 1, height: s.height)), with: .color(.secondary))
          }
          ctx.fill(
            Path(
              roundedRect: CGRect(x: half ? (v < 0 ? w - a : w) : 0, y: 8, width: a, height: 6),
              cornerRadius: 3), with: .color(half ? (v < 0 ? jade : amber) : c))
        }
      }.frame(height: page == .regrowth ? 36 : 22)
    }
  }
  func connections(_ row: Finding) -> some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading) {
        Text(row.group).foregroundStyle(jade)
        Text(row.name).font(.headline)
      }.frame(width: 175, alignment: .leading)
      Canvas { ctx, s in
        for i in row.links.indices {
          var p = Path()
          p.move(to: CGPoint(x: 0, y: s.height / 2))
          let y = (CGFloat(i) + 0.5) * s.height / CGFloat(row.links.count)
          p.addCurve(
            to: CGPoint(x: s.width, y: y), control1: CGPoint(x: s.width * 0.55, y: s.height / 2),
            control2: CGPoint(x: s.width * 0.45, y: y))
          ctx.stroke(p, with: .color(linkColor(row.links[i]).opacity(0.8)), lineWidth: 1.5)
        }
      }.frame(width: 110)
      VStack(spacing: 0) {
        ForEach(Array(row.links.enumerated()), id: \.offset) { i, key in
          let count = report.rows.filter { $0.links.contains(key) }.count
          Button {
            link = key
          } label: {
            HStack {
              Circle().fill(linkColor(key)).frame(width: 7, height: 7)
              Text(key).lineLimit(1).truncationMode(.middle)
              Spacer()
              Text(count == 1 ? "1 container" : "\(count) containers").foregroundStyle(.secondary)
            }.font(.callout.monospaced()).padding(.horizontal, 10).frame(height: 32).background(
              .white.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
          }
          .buttonStyle(.plain).help(key).frame(height: 39)
        }
      }
    }.fixedSize(horizontal: false, vertical: true)
  }
  func atlas(_ list: [Int]) -> some View {
    let data = list.filter { (report.rows[$0].gbValue ?? 0) > 0 }.prefix(32).map { i in
      Row(
        id: String(i), ref: "-", key: "", title: report.rows[i].name, category: "", owner: "",
        size: report.rows[i].gbValue, reason: "", detail: "", cost: "", prevent: "", returned: "",
        paths: [], held: true, rank: nil, bound: nil)
    }
    return GeometryReader { g in
      ForEach(partition(data, CGRect(origin: .zero, size: g.size))) { tile in
        let i = Int(tile.id) ?? 0
        let color = purple
        Button {
          focus = i
        } label: {
          ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(color.opacity(focus == i ? 0.43 : 0.19))
            if tile.rect.width > 74 && tile.rect.height > 44 {
              VStack(alignment: .leading) {
                Text(tile.row.title).lineLimit(1)
                Text(gb(tile.row.size)).font(.caption.monospaced()).foregroundStyle(color)
              }.padding(7)
            }
          }.frame(width: max(0, tile.rect.width - 3), height: max(0, tile.rect.height - 3))
            .clipped()
        }.buttonStyle(.plain).position(x: tile.rect.midX, y: tile.rect.midY).help(tile.row.title)
      }
    }.frame(height: data.isEmpty ? 0 : 230)
  }
}
