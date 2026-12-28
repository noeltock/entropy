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
  let colors = [purple, jade, sky, amber, orchid]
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
    let list = ids
    let maxSize = list.map { abs(report.rows[$0].gbValue ?? 0) }.max() ?? 1
    let pick = focus.flatMap { list.contains($0) ? $0 : nil } ?? list.first
    VStack(alignment: .leading, spacing: 14) {
      Text(report.note).foregroundStyle(.secondary).textSelection(.enabled)
      HStack {
        Text("\(list.count) results").fontWeight(.semibold)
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
        if page == .atlas { atlas(list) }
        if page == .orb && !r.links.isEmpty { connections(r) }
        VStack(alignment: .leading, spacing: 6) {
          HStack {
            Text(r.name).font(.headline).lineLimit(2)
            Spacer()
            Text(r.group).foregroundStyle(Neon.highlight).font(.callout.monospaced())
          }
          Text(r.detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
          if page == .atlas || page == .footprint {
            Button(page == .atlas ? "Explore directory →" : "Reveal in Finder") { open(r.detail) }
              .buttonStyle(.link)
          }
        }.padding(14).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        LazyVStack(spacing: 2) {
          ForEach(list, id: \.self) { i in
            let row = report.rows[i]
            Button {
              focus = i
            } label: {
              HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                  Text(row.name).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                  Text(row.group).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(
                    1)
                }.frame(width: 210, alignment: .leading)
                chart(row, maxSize, i)
                Text(metric(row)).font(.callout.monospaced()).frame(
                  width: 110, alignment: .trailing)
              }.padding(.horizontal, 12).frame(height: 49).contentShape(Rectangle())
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
      return r.links.isEmpty ? "Summary" : "\(r.links.count) links"
    }
    if page == .changes, let n = r.gbValue { return delta(n) }
    return gb(r.gbValue, digits: 2)
  }
  @ViewBuilder func chart(_ row: Finding, _ peak: Double, _ i: Int) -> some View {
    if page == .orb {
      Text(row.links.first ?? row.detail).font(.callout.monospaced()).foregroundStyle(.secondary)
        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
    } else {
      Canvas { ctx, s in
        let c = colors[i % colors.count]
        if page == .regrowth {
          let w = s.width / CGFloat(max(1, row.samples.count))
          let top = max(0.001, row.samples.compactMap { $0 }.max() ?? 0)
          for (j, n) in row.samples.enumerated() {
            let p = Path(
              roundedRect: CGRect(x: CGFloat(j) * w, y: 0, width: max(1, w - 2), height: s.height),
              cornerRadius: 2)
            if let n {
              ctx.fill(p, with: .color(c.opacity(0.12 + 0.83 * n / top)))
            } else {
              ctx.stroke(p, with: .color(.secondary.opacity(0.3)))
            }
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
              roundedRect: CGRect(x: half ? (v < 0 ? w - a : w) : 0, y: 6, width: a, height: 10),
              cornerRadius: 3), with: .color(half ? (v < 0 ? jade : amber) : c))
        }
      }.frame(height: 22)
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
          ctx.stroke(p, with: .color(colors[i % colors.count].opacity(0.8)), lineWidth: 1.5)
        }
      }.frame(width: 110)
      VStack(spacing: 0) {
        ForEach(Array(row.links.enumerated()), id: \.offset) { i, key in
          let count = report.rows.filter { $0.links.contains(key) }.count
          Button {
            link = key
          } label: {
            HStack {
              Circle().fill(colors[i % colors.count]).frame(width: 7, height: 7)
              Text(key).lineLimit(1).truncationMode(.middle)
              Spacer()
              Text("\(count) attached").foregroundStyle(.secondary)
            }.font(.callout.monospaced()).padding(.horizontal, 10).frame(height: 32).background(
              .white.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
          }
          .buttonStyle(.plain).help(key).frame(height: 39).disabled(key.hasPrefix("bind:"))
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
        let color = colors[i % colors.count]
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
