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
  var base: URL {
    folder ?? m.atlasOrigin?.folder
      ?? home.appendingPathComponent(page == .atlas ? "Library/Caches" : "dev")
  }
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
          open: { item in
            let path = item.detail
            if page == .footprint {
              m.explore(path)
            } else if page == .atlas && item.group == "Directory" {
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

private func engineColor(_ kind: String) -> Color {
  switch kind {
  case "Volumes": return Neon.highlight
  case "Images": return sky
  case "Containers": return jade
  case "Build cache": return orchid
  default: return .secondary
  }
}

struct DiagnosticPlot: View {
  let report: Diagnosis, page: Page
  var filter = ""
  var open: (Finding) -> Void = { _ in }
  @Local var focus: Int?
  @Local var link = ""
  @Local var projectLayout = "Strata"
  @Local var resource = "All"
  var resources: [String] {
    let kinds = Set(report.rows.map(\.engineKind))
    let guest = ["Volumes", "Images", "Containers", "Build cache"].filter(kinds.contains)
    return (guest.isEmpty ? [] : ["All"] + guest) + (kinds.contains("On Mac") ? ["On Mac"] : [])
  }
  var active: String { resources.contains(resource) ? resource : resources.first ?? "" }
  var overview: Bool { page == .orb && active == "All" }
  var strataRows: [Finding] {
    if overview { return report.rows.map(\.byEngineKind) }
    if page == .atlas || (page == .orb && active != "Containers") {
      return report.rows.map { r in
        Finding(
          name: r.name, group: r.name, detail: r.detail, gbValue: r.gbValue,
          modifiedAt: r.modifiedAt, lastUsedAt: r.lastUsedAt)
      }
    }
    return report.rows
  }
  @Local var overviewLayout = "Strata"
  var layoutChoice: Binding<String> { overview ? $overviewLayout : $projectLayout }
  @Local var byName = false
  func linkColor(_ key: String) -> Color {
    key.hasPrefix("volume:") ? amber : key.hasPrefix("bind:") ? sky : purple
  }
  var ids: [Int] {
    let category = page == .orb ? active : ""
    return report.rows.indices.filter { i in
      let r = report.rows[i]
      return
        (page != .orb || (category == "All" ? r.engineKind != "On Mac" : r.engineKind == category))
        && (link.isEmpty || r.links.contains(link))
        && (filter.isEmpty
          || ([r.name, r.group, r.detail, page == .orb ? r.engineKind : ""] + r.links).joined(
            separator: " "
          )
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
      ?? list.first
    VStack(alignment: .leading, spacing: 14) {
      if let flux = report.flux {
        Text(report.note).font(.title3.weight(.medium)).textSelection(.enabled)
        FluxPlot(flux: flux)
        Text("Folder changes").font(.headline)
        Text("Growth uses space. Rows can overlap. Filtering only changes the list below.").font(
          .callout
        ).foregroundStyle(.secondary)
      } else {
        Text(report.note).foregroundStyle(.secondary).textSelection(.enabled)
      }
      if page == .orb && !resources.isEmpty {
        if active != "On Mac", let disk = report.rows.first(where: { $0.engineKind == "On Mac" }) {
          HStack {
            Text("Virtual disk on Mac")
            Spacer()
            Text(gb(disk.gbValue)).monospacedDigit()
          }
          .font(.callout).foregroundStyle(.secondary)
        }
        Picker(
          "Storage",
          selection: Binding(
            get: { active },
            set: {
              resource = $0
              link = ""
              focus = nil
            })
        ) {
          ForEach(resources, id: \.self) { key in Text(key).tag(key) }
        }.labelsHidden().pickerStyle(.segmented)
      }
      HStack {
        Text("\(list.count) results").fontWeight(.semibold)
        Picker("Sort", selection: $byName) {
          Text("Magnitude").tag(false)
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
          Text(dateText(first) + "  →  " + dateText(last)).font(.callout.monospacedDigit())
            .foregroundStyle(.secondary)
        }
      }
      if let pick {
        let r = report.rows[pick]
        if page == .atlas || page == .footprint || (page == .orb && active != "On Mac") {
          if page == .orb {
            let missing = list.filter { report.rows[$0].gbValue == nil }.count
            if missing > 0 {
              Text("\(missing) without individual sizes · no separate tiles").font(
                .caption.monospacedDigit()
              ).foregroundStyle(.secondary)
            }
          }
          let measured = list.filter { (report.rows[$0].gbValue ?? 0) > 0 }.sorted {
            (report.rows[$0].gbValue ?? 0) > (report.rows[$1].gbValue ?? 0)
          }
          if !measured.isEmpty {
            let total = measured.reduce(0.0) { $0 + (report.rows[$1].gbValue ?? 0) }
            let grouped = overview || page == .footprint || (page == .orb && active == "Containers")
            HStack {
              Text(gb(total)).font(.title2.monospacedDigit().weight(.medium))
              Text(
                overview
                  ? "measured in engine"
                  : page == .orb && active == "Images"
                    ? "image layers"
                    : page == .orb && active == "Containers" ? "writable layers" : "measured"
              ).foregroundStyle(.secondary)
              Spacer()
              Picker("Layout", selection: layoutChoice) {
                ForEach(["Strata", "Map", "Strip"], id: \.self) { Text($0).tag($0) }
              }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            if layoutChoice.wrappedValue == "Strata" {
              Text(
                !grouped
                  ? "Area by item · Largest first"
                  : page == .orb
                    ? (overview
                      ? "Width by resource type · Area by item"
                      : "Width by Compose project · Area by writable layer")
                    : "Width by project · Area by folder"
              ).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
              Strata(
                rows: strataRows, ids: measured, selected: pick, total: total, engine: overview,
                projectMarks: page == .footprint
              ) { index in
                let item = report.rows[index]
                if overview {
                  resource = item.engineKind
                  link = ""
                  focus = index
                } else if page == .atlas && item.group == "Directory" {
                  open(item)
                } else {
                  focus = index
                }
              }
            } else {
              atlas(
                measured, pick, total,
                strip: layoutChoice.wrappedValue == "Strip")
              if overview {
                HStack {
                  ForEach(StrataColumn.grouped(strataRows, ids: measured), id: \.name) { group in
                    VStack(alignment: .leading) {
                      Text(group.name).foregroundStyle(engineColor(group.name))
                      Text(gb(group.amount)).monospacedDigit()
                    }.frame(maxWidth: .infinity, alignment: .leading)
                  }
                }.font(.callout)
              }
            }
          }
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
            Text(metric(r)).font(.headline.monospacedDigit())
            Text(page == .orb ? r.engineLabel : r.group).foregroundStyle(
              page == .orb ? engineColor(r.engineKind) : Neon.highlight
            ).font(.callout.monospacedDigit())
          }
          if page == .footprint {
            let items = report.rows.filter { $0.group == r.group }
            let measured = items.compactMap { $0.gbValue }
            Text(
              "\(r.group)  ·  \(gb(measured.reduce(0,+))) across \(measured.count) of \(items.count) folders measured"
            ).font(.callout.monospacedDigit())
          }
          if let age = r.recency {
            Text(age).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
          }
          Text(r.detail).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
          if page == .atlas || page == .footprint {
            Button(
              page == .footprint || r.group == "Directory"
                ? "Explore directory →" : "Reveal in Finder"
            ) { open(r) }
            .buttonStyle(.link)
          }
        }.padding(14).background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        HStack(spacing: 12) {
          Text(page == .orb ? "Resource" : "Source").frame(width: 210, alignment: .leading)
          Text(
            page == .orb
              ? "Details"
              : page == .changes
                ? "← Shrank      ·      Grew →"
                : page == .regrowth
                  ? "Low ○    Latest ●     0 – " + gb(maxSize) : "Location"
          ).frame(maxWidth: .infinity, alignment: page == .changes ? .center : .leading)
          Text(
            page == .regrowth
              ? "Gain / current" : page == .changes ? "Change" : page == .orb ? "Size" : "Allocated"
          ).frame(width: 110, alignment: .trailing)
        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary).padding(.horizontal, 12)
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
                  if page == .footprint || page == .orb
                    || (page == .regrowth && row.group.hasPrefix("Seen after"))
                  {
                    Text(page == .orb ? row.engineLabel : row.group).font(
                      .caption.monospacedDigit()
                    )
                    .foregroundStyle(page == .orb ? engineColor(row.engineKind) : Color.secondary)
                    .lineLimit(
                      1)
                  }
                }.frame(width: 210, alignment: .leading)
                if page == .changes || page == .regrowth {
                  chart(row, maxSize, i)
                } else {
                  Text(row.detail).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    .truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                }
                VStack(alignment: .trailing, spacing: 3) {
                  Text(metric(row)).font(.callout.monospacedDigit())
                  if let age = row.recency {
                    Text(age).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                      .lineLimit(1)
                      .minimumScaleFactor(0.8)
                  }
                  if page == .regrowth, let latest = row.samples.last ?? nil {
                    Text(gb(latest) + " now").font(.caption.monospacedDigit()).foregroundStyle(
                      .secondary)
                  }
                }.frame(
                  width: 110, alignment: .trailing)
              }.padding(.horizontal, 12).frame(height: page == .changes || page == .atlas ? 36 : 49)
                .contentShape(Rectangle())
            }.buttonStyle(.plain).background(
              pick == i ? purple.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 9)
            ).focusEdge(pick == i)
          }
        }
      } else {
        ContentUnavailableView(
          page == .changes && filter.isEmpty
            ? "No matched folder sizes changed" : "No matching observations",
          systemImage: "magnifyingglass",
          description: Text("Try a different scope or collect another scan."))
      }
    }
  }
  func metric(_ r: Finding) -> String {
    if page == .changes || (page == .regrowth && !r.group.hasPrefix("Seen after")),
      let n = r.gbValue
    {
      return delta(n)
    }
    return gb(r.gbValue)
  }
  @ViewBuilder func chart(_ row: Finding, _ peak: Double, _ i: Int) -> some View {
    if row.gbValue == nil {
      Text("Unmeasured").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
    } else {
      Canvas { ctx, s in
        let c = page == .orb ? engineColor(row.engineKind) : purple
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
          let a = peak > 0 ? w * abs(v) / peak : 0
          if half {
            ctx.fill(Path(CGRect(x: w, y: 0, width: 1, height: s.height)), with: .color(.secondary))
          }
          ctx.fill(
            Path(
              roundedRect: CGRect(x: half ? (v < 0 ? w - a : w) : 0, y: 6, width: a, height: 10),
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
            }.font(.callout.monospacedDigit()).padding(.horizontal, 10).frame(height: 32)
              .background(
                .white.opacity(0.045), in: RoundedRectangle(cornerRadius: 7))
          }
          .buttonStyle(.plain).help(key).frame(height: 39)
        }
      }
    }.fixedSize(horizontal: false, vertical: true)
  }
  func layout(_ data: [Row], _ size: CGSize, _ total: Double, strip: Bool) -> [Tile] {
    if !strip { return partition(data, CGRect(origin: .zero, size: size)) }
    var x: CGFloat = 0
    return data.map { row in
      let width = size.width * (row.size ?? 0) / total
      defer { x += width }
      return Tile(row: row, rect: CGRect(x: x, y: 0, width: width, height: size.height))
    }
  }
  func atlas(_ list: [Int], _ selected: Int, _ total: Double, strip: Bool) -> some View {
    let data = list.map { i in
      Row(
        id: String(i), ref: "-", key: "",
        title: page == .footprint
          ? report.rows[i].group + " / " + report.rows[i].name : report.rows[i].name, category: "",
        owner: "",
        size: report.rows[i].gbValue, reason: "", detail: "", cost: "", prevent: "", returned: "",
        paths: [], held: true, rank: nil, bound: nil)
    }
    return GeometryReader { g in
      ForEach(layout(data, g.size, total, strip: strip)) { tile in
        let i = Int(tile.id) ?? 0
        let color = page == .orb ? engineColor(report.rows[i].engineKind) : purple
        Button {
          focus = i
        } label: {
          ZStack(alignment: .topLeading) {
            Rectangle().fill(
              color.opacity(selected == i ? 0.49 : 0.16 + 0.16 * sqrt((tile.row.size ?? 0) / total))
            )
            .overlay {
              if selected == i { Rectangle().strokeBorder(Neon.selection, lineWidth: 1.5) }
            }
            if tile.rect.width > 74 && tile.rect.height > 44 {
              VStack(alignment: .leading) {
                Text(tile.row.title).lineLimit(1)
                Text(gb(tile.row.size)).font(.callout.monospacedDigit())
                if tile.rect.height > 85 && tile.rect.width > 110 {
                  Spacer()
                  Text(
                    ((tile.row.size ?? 0) / total).formatted(.percent.precision(.fractionLength(1)))
                  ).font(.callout.monospacedDigit()).foregroundStyle(.white.opacity(0.78))
                }
              }.padding(7)
            }
          }.frame(width: max(0, tile.rect.width - 1), height: max(0, tile.rect.height - 1))
            .clipped()
        }.buttonStyle(.plain).position(x: tile.rect.midX, y: tile.rect.midY).help(
          tile.row.title + " · " + gb(tile.row.size))
      }
    }.frame(height: data.isEmpty ? 0 : strip ? 30 : 248)
  }
}

// Load only small, local image files from the project the user chose to measure.
private struct ProjectMark: View {
  let folder: URL
  @Local private var image: NSImage?
  var body: some View {
    Group {
      if let image {
        Image(nsImage: image).resizable().scaledToFit()
      } else {
        Image(systemName: "folder")
      }
    }.frame(width: 14, height: 14).accessibilityHidden(true)
      .task(id: folder) {
        image = nil
        let root = folder
        let bytes = await Task.detached(priority: .utility) { () -> Data? in
          for name in [
            "public/favicon.png", "favicon.png", "public/favicon.ico", "favicon.ico",
            "app/icon.png",
          ] {
            let url = root.appendingPathComponent(name)
            var info = stat()
            guard url.resolvingSymlinksInPath().path == url.path,
              lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_size > 0, info.st_size <= 524288,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let kind = CGImageSourceGetType(source) as String?,
              ["public.png", "com.microsoft.ico"].contains(kind),
              let icon = CGImageSourceCreateThumbnailAtIndex(
                source, 0,
                [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: 32,
                ] as CFDictionary)
            else { continue }
            return NSBitmapImageRep(cgImage: icon).representation(using: .png, properties: [:])
          }
          return nil
        }.value
        if !Task.isCancelled, let bytes { image = NSImage(data: bytes) }
      }
  }
}

struct Strata: View {
  let rows: [Finding], ids: [Int], selected: Int, total: Double
  var engine = false
  var homeView = false
  var worktree = false
  func shade(_ group: String, _ i: Int) -> Color {
    if engine { return engineColor(group) }
    if homeView {
      switch group {
      case "OrbStack": return Neon.highlight
      case "User Data": return sky
      case "Caches": return Color(0x909BFF)
      case "Worktrees": return Color(0xD4F561)
      case "Agent Data": return orchid
      default: return sky
      }
    }
    return Neon.series[i % Neon.series.count]
  }
  var projectMarks = false
  var preview: ((Int) -> Void)? = nil
  @Environment(\.accessibilityReduceMotion) private var reduced
  let choose: (Int) -> Void
  @Local var hover: Int?

  var body: some View {
    let groups = StrataColumn.grouped(rows, ids: ids)
    let target = hover.flatMap { ids.contains($0) ? $0 : nil } ?? selected
    VStack(alignment: .leading, spacing: 12) {
      GeometryReader { ruler in
        HStack(spacing: 0) {
          ForEach(groups.indices, id: \.self) { i in
            let group = groups[i]
            let key = gb(group.amount)
            let first = group.items[0]
            Button {
              choose(first)
            } label: {
              HStack(spacing: 4) {
                if projectMarks && ruler.size.width * group.amount / total > 92 {
                  ProjectMark(
                    folder: URL(fileURLWithPath: rows[first].detail).deletingLastPathComponent())
                }
                ViewThatFits(in: .horizontal) {
                  HStack {
                    Text(group.name).fontWeight(.semibold).fixedSize()
                    Spacer()
                    Text(key).fixedSize()
                  }
                  Text(group.name).fixedSize()
                  Text(key).fixedSize()
                  Color.clear
                }
              }.font(.callout.monospacedDigit()).foregroundStyle(shade(group.name, i))
                .padding(.horizontal, 3).frame(
                  width: ruler.size.width * group.amount / total, alignment: .leading
                )
                .clipped().contentShape(Rectangle())
            }.buttonStyle(.plain).help(group.name + " · " + key)
          }
        }
      }.frame(height: 15)
      GeometryReader { geo in
        let cells = StrataColumn.layout(groups, rows: rows, size: geo.size)
        ZStack(alignment: .topLeading) {
          ForEach(cells, id: \.index) { cell in
            tile(cell, active: target == cell.index)
              .position(x: cell.rect.midX, y: cell.rect.midY)
          }
        }.frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading).clipped()
      }.frame(height: homeView ? 426 : 320)
        .task(id: hover) {
          guard let hover, preview != nil else { return }
          do { try await Task.sleep(for: .milliseconds(85)) } catch { return }
          if ids.contains(hover) { preview?(hover) }
        }
        .animation(reduced ? nil : .easeInOut(duration: 0.24), value: ids)
      HStack {
        Text(
          rows[target].group == rows[target].name
            ? rows[target].name : rows[target].group + "  /  " + rows[target].name
        ).lineLimit(1).truncationMode(.middle)
        Spacer()
        if let age = rows[target].recency { Text(age) }
        if let value = rows[target].gbValue {
          Text(
            gb(value) + "  ·  " + (value / total).formatted(.percent.precision(.fractionLength(1)))
              + (homeView ? " of chart" : "")
          ).fixedSize()
        }
      }.font(.callout.monospacedDigit()).foregroundStyle(.secondary)
    }
  }

  func tile(_ cell: StrataColumn.Cell, active: Bool) -> some View {
    let r = rows[cell.index]
    let w = cell.rect.width
    let h = cell.rect.height
    let color =
      worktree ? (r.detail == "Protected" ? sky : Neon.highlight) : shade(r.group, cell.column)
    return Button {
      choose(cell.index)
    } label: {
      ZStack(alignment: .topLeading) {
        RoundedRectangle(cornerRadius: 6).fill(
          color.opacity((hover == cell.index ? 0.45 : 0.34) - Double(min(3, cell.rank)) * 0.06)
            .gradient)
        if w > 118 && h > 92 {
          Canvas { ctx, size in
            for x in stride(from: 3.0, to: size.width, by: 5) {
              let depth = (0.12 + 0.07 * sin(x / 23)) * size.height
              for y in stride(from: 0.0, to: depth, by: 5) {
                let dot = CGRect(x: x, y: size.height - y - 3, width: 1.5, height: 1.5)
                ctx.fill(Path(dot), with: .color(color.opacity(0.32 * (1 - y / depth))))
              }
            }
          }.allowsHitTesting(false)
        }
        if w > 56 && h > 48 {
          VStack(alignment: .leading, spacing: 3) {
            Text(r.name).font(
              .system(size: w > 170 && h > 100 ? 19 : w > 90 ? 14 : 11, weight: .semibold)
            ).lineLimit(1).truncationMode(.middle)
            Text(gb(r.gbValue)).font(.system(size: w > 90 ? 13 : 11).monospacedDigit()).lineLimit(1)
              .minimumScaleFactor(0.75).foregroundStyle(.white.opacity(0.84))
            if h > 75, w > 125, let age = r.recency {
              Text(age).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
          }.padding(.horizontal, w > 170 ? 14 : w > 90 ? 8 : 4).padding(.top, h > 100 ? 14 : 5)
        } else if w > 29 && h > 19 {
          HStack(spacing: 3) {
            if w > 137 || (w > 96 && r.name.count < 6) {
              Text(r.name).lineLimit(1)
              Spacer(minLength: 0)
            }
            Text(gb(r.gbValue)).font(w < 46 ? .caption2 : .callout).monospacedDigit().lineLimit(1)
              .minimumScaleFactor(0.7)
          }.padding(.horizontal, w < 46 ? 1 : 4).frame(width: w, height: h)
        }
      }.font(.callout).frame(width: w, height: h, alignment: .topLeading).clipped()
        .overlay {
          RoundedRectangle(cornerRadius: 5).inset(by: 1.5).strokeBorder(
            hover == cell.index ? color.opacity(0.75) : .white.opacity(active ? 0.1 : 0),
            lineWidth: 1)
        }
        .overlay { RoundedRectangle(cornerRadius: 6).stroke(Neon.base, lineWidth: 3) }
        .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityLabel(r.group + " / " + r.name + " · " + gb(r.gbValue))
      .help(r.group + " / " + r.name + " · " + gb(r.gbValue))
      .onHover { over in if over { hover = cell.index } else if hover == cell.index { hover = nil }
      }
  }
}

// Keep a common zero and allow intermediate balances outside the observed range.
struct FluxPlot: View {
  let flux: Flux
  struct Step {
    let title: String, start: Double, end: Double, color: Color
    var bookend = false, unknown = false
  }
  var steps: [Step] {
    let first = flux.freeBeforeGB
    let swap = first + (flux.swapEffectGB ?? 0)
    let paths = swap + flux.matchedEffectGB
    var items = [Step(title: "Free before", start: 0, end: first, color: purple, bookend: true)]
    if flux.swapEffectGB != nil {
      items.append(Step(title: "Swap", start: first, end: swap, color: sky))
    }
    if flux.matchedRoots > 0 {
      items.append(Step(title: "Matched folders", start: swap, end: paths, color: jade))
    }
    items.append(
      Step(
        title: "Unexplained", start: paths, end: flux.freeAfterGB, color: .secondary, unknown: true)
    )
    items.append(
      Step(title: "Free now", start: 0, end: flux.freeAfterGB, color: purple, bookend: true))
    return items
  }
  var body: some View {
    let items = steps
    let bounds = items.flatMap { [$0.start, $0.end] }
    let low = bounds.min() ?? 0
    let span = max(0.000001, (bounds.max() ?? 0) - low)
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("Free space").font(.headline)
        Spacer()
        Text("− consumed    + returned").font(.caption.monospacedDigit()).foregroundStyle(
          .secondary)
      }
      VStack(spacing: 0) {
        ForEach(items.indices, id: \.self) { i in
          let step = items[i]
          HStack(spacing: 12) {
            Text(step.title).frame(width: 115, alignment: .leading)
            Canvas { ctx, size in
              let scale = size.width / span
              let a = (step.start - low) * scale
              let b = (step.end - low) * scale
              let box = CGRect(x: min(a, b), y: 7, width: abs(a - b), height: 16)
              ctx.fill(
                Path(CGRect(x: -low * scale, y: 0, width: 1, height: size.height)),
                with: .color(.secondary.opacity(0.35)))
              if i > 0 {
                let x = i == items.count - 1 ? b : a
                ctx.fill(
                  Path(CGRect(x: min(x, size.width - 1), y: 0, width: 1, height: 7)),
                  with: .color(.secondary))
              }
              if i < items.count - 1 {
                ctx.fill(
                  Path(CGRect(x: min(b, size.width - 1), y: 23, width: 1, height: 7)),
                  with: .color(.secondary))
              }
              ctx.fill(Path(box), with: .color(step.color.opacity(step.unknown ? 0.25 : 0.78)))
              if step.unknown {
                ctx.clip(to: Path(box))
                for x in stride(from: box.minX - 16, to: box.maxX, by: 5) {
                  var line = Path()
                  line.move(to: CGPoint(x: x, y: 23))
                  line.addLine(to: CGPoint(x: x + 16, y: 7))
                  ctx.stroke(line, with: .color(.secondary), lineWidth: 1)
                }
              }
            }.frame(height: 30)
            Text(step.bookend ? gb(step.end, digits: 2) : delta(step.end - step.start)).font(
              .callout.monospacedDigit()
            ).frame(width: 106, alignment: .trailing)
          }.accessibilityElement(children: .combine)
        }
      }
      if let before = flux.swapBeforeGB, let after = flux.swapAfterGB {
        Text("Allocated swap   " + gb(before, digits: 2) + " → " + gb(after, digits: 2)).font(
          .callout.monospacedDigit()
        ).foregroundStyle(sky)
      }
      Text(
        "\(flux.matchedRoots) matched folders · \(flux.excludedKeys) excluded. Shared blocks, missing samples and activity outside the scan can affect the unexplained balance."
      ).font(.callout).foregroundStyle(.secondary)
    }.padding(14).background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 12))
  }
}
