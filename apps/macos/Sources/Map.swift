import SwiftUI

struct Tile: Identifiable {
  let row: Row, rect: CGRect
  var id: String { row.id }
}
// Split near the weight midpoint, always along the longest side.
func partition(_ rows: [Row], _ area: CGRect, _ weights: [String: Double]? = nil) -> [Tile] {
  guard let first = rows.first else { return [] }
  if rows.count == 1 { return [Tile(row: first, rect: area)] }
  func amount(_ r: Row) -> Double { weights?[r.id] ?? r.size ?? 0 }
  let total = rows.reduce(0) { $0 + amount($1) }
  guard total > 0 else { return [] }
  var n = 1
  var sum = amount(first)
  while n < rows.count - 1 {
    let next = amount(rows[n])
    if abs(sum + next - total / 2) > abs(sum - total / 2) { break }
    sum += next
    n += 1
  }
  let horizontal = area.width >= area.height
  let (a, b) = area.divided(
    atDistance: (horizontal ? area.width : area.height) * sum / total,
    from: horizontal ? .minXEdge : .minYEdge)
  return partition(Array(rows.prefix(n)), a, weights)
    + partition(Array(rows.dropFirst(n)), b, weights)
}
struct TreeMap: View {
  @ObservedObject var m: Store
  private let reviewColor = Color(0x574A78)
  private let protectedColor = Color(0x344B55)
  @Local var focus: String?
  @Local var filter = 0
  @Local var showPrivate = false
  var privateView: Bool { showPrivate && m.measuredRun == m.data.run }
  func amount(_ row: Row) -> Double? { privateView ? m.allocation[row.id] : row.size }
  var trees: [Row] { m.data.rows.filter { $0.tree && (filter == 0 || (filter == 1) != $0.locked) } }
  var measured: [Row] {
    trees.filter { (amount($0) ?? 0) > 0 }.sorted { (amount($0) ?? 0) > (amount($1) ?? 0) }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("Worktrees").font(.largeTitle.bold())
        Spacer()
        if m.measuring {
          ProgressView().controlSize(.small)
          Text("Measuring…")
        } else if m.measuredRun == m.data.run {
          Picker("Area", selection: $showPrivate) {
            Text("Occupied").tag(false)
            Text("Private").tag(true)
          }.labelsHidden().pickerStyle(.segmented).fixedSize()
        } else {
          Button("Measure private data") { m.measure() }.disabled(m.working || !m.problem.isEmpty)
            .help("Read APFS allocation for reviewable worktrees only. Budget of 25 seconds.")
        }
        Picker("Filter", selection: $filter) {
          Text("All").tag(0)
          Text("Review").tag(1)
          Text("Protected").tag(2)
        }.labelsHidden().pickerStyle(.segmented).fixedSize().disabled(privateView)
      }
      Text(
        privateView
          ? "Area shows private file data in reviewable checkouts. Hard links are excluded. Recovery can still differ."
          : "Area shows space used, including shared files. Measure private data to compare what each group uses exclusively."
      ).foregroundStyle(.secondary)
      HStack(spacing: 16) {
        key("Review", reviewColor)
        key("Protected", protectedColor)
        Spacer()
        let missing = trees.filter { amount($0) == nil }.count
        if missing > 0 { Text("\(missing) unmeasured").foregroundStyle(.secondary) }
        Text("\(measured.count) measured groups").foregroundStyle(.secondary)
      }.font(.callout)
      GeometryReader { g in
        let tiles = partition(
          measured, CGRect(origin: .zero, size: g.size), privateView ? m.allocation : nil)
        ZStack(alignment: .topLeading) {
          if tiles.isEmpty {
            ContentUnavailableView(
              "No complete measurements", systemImage: "externaldrive.badge.questionmark")
          }
          ForEach(tiles) { tile in
            block(tile)
          }
        }.frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
      }.frame(height: 320)
      HStack {
        if let r = trees.first(where: { $0.id == focus }) {
          Image(systemName: r.locked ? "lock" : "arrow.triangle.branch")
          Text(r.title).lineLimit(1).truncationMode(.middle)
          Spacer()
          Text(gb(amount(r))).font(.callout.monospaced())
        } else {
          Text(
            "The list shows occupied space. Protected folders skip the private check. Unknown and zero values have no area."
          )
        }
      }.font(.callout).foregroundStyle(.secondary).frame(height: 18)
      Divider()
      ForEach(trees) { r in ItemView(m: m, row: r) }
    }
    .onChange(of: m.measuredRun) {
      if m.measuredRun != nil {
        filter = 0
        showPrivate = true
      }
    }
    .onChange(of: showPrivate) { if showPrivate { filter = 0 } }
  }
  func key(_ title: String, _ color: Color) -> some View {
    HStack(spacing: 6) {
      RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 11, height: 11)
      Text(title)
    }
  }
  func block(_ tile: Tile) -> some View {
    let r = tile.row
    let w = max(0, tile.rect.width - 1)
    let h = max(0, tile.rect.height - 1)
    let color = r.locked ? protectedColor : reviewColor
    let display = r.owner == "small" ? "Other repos" : r.owner
    return Button {
      m.detail = r
    } label: {
      ZStack(alignment: .topLeading) {
        Rectangle().fill(color).overlay {
          if focus == r.id { Rectangle().strokeBorder(Neon.selection, lineWidth: 1.5) }
        }
        if w > 48 && h > 24 {
          VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
              if r.locked { Image(systemName: "lock.fill").font(.caption2) }
              Text(display).font(.system(size: w > 120 && h > 78 ? 15 : 11, weight: .semibold))
                .lineLimit(1)
            }
            if h > 49 && w > 48 {
              Text(gb(amount(r))).font(
                .system(size: w > 120 && h > 78 ? 19 : 11.5, weight: .medium, design: .monospaced)
              ).lineLimit(1).minimumScaleFactor(0.78)
            }
            if !r.locked && h > 88 && w > 100 {
              Spacer()
              Text("\(r.paths.count) checkouts").font(.callout).opacity(0.85)
            }
          }.padding(w > 110 && h > 75 ? 12 : 6).foregroundStyle(.white)
        }
      }.frame(width: w, height: h, alignment: .topLeading).clipped().contentShape(Rectangle())
    }.buttonStyle(.plain).help(r.title + " · " + gb(amount(r))).accessibilityLabel(
      r.title + " " + gb(amount(r))
    ).opacity(focus == nil || focus == r.id ? 1 : 0.69)
      .onHover { b in if b { focus = r.id } else if focus == r.id { focus = nil } }
      .offset(x: tile.rect.minX + 1.5, y: tile.rect.minY + 1.5)
  }
}

// Each row appears once. The final column absorbs the long tail without enlarging tiny items.
struct StrataColumn {
  let name: String
  let items: [Int]
  let amount: Double

  static func grouped(_ rows: [Finding], ids: [Int]) -> [Self] {
    let positive = ids.filter { (rows[$0].gbValue ?? 0) > 0 }
    let groups = Dictionary(grouping: positive) { rows[$0].group }
    func column(_ name: String, _ items: [Int]) -> Self {
      Self(name: name, items: items, amount: items.reduce(0) { $0 + (rows[$1].gbValue ?? 0) })
    }
    var ordered = [StrataColumn]()
    for (key, values) in groups { ordered.append(column(key, values)) }
    ordered.sort { left, right in
      if left.amount == right.amount { return left.name < right.name }
      return left.amount > right.amount
    }
    guard ordered.count > 6 else { return ordered }
    let tail = ordered.dropFirst(5)
    return Array(ordered.prefix(5)) + [column("Other (\(tail.count))", tail.flatMap(\.items))]
  }

  struct Cell {
    let index: Int, column: Int, rank: Int, rect: CGRect
  }
  static func layout(_ columns: [Self], rows: [Finding], size: CGSize) -> [Cell] {
    let total = columns.reduce(0) { $0 + $1.amount }
    var cells = [Cell]()
    var x = 0.0
    for (i, group) in columns.enumerated() {
      let width = size.width * group.amount / total
      var y = 0.0
      for (j, id) in group.items.enumerated() {
        let height = size.height * (rows[id].gbValue ?? 0) / group.amount
        cells.append(
          Cell(
            index: id, column: i, rank: j, rect: CGRect(x: x, y: y, width: width, height: height)))
        y += height
      }
      x += width
    }
    return cells
  }
}
