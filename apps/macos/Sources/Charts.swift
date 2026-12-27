import SwiftUI

extension Color {
  init(_ hex: Int) {
    self.init(
      .sRGB, red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
      blue: Double(hex & 255) / 255)
  }
}
let purple = Color(0xAB8BFF)
let sky = Color(0x63B8FF)
let jade = Color(0x47E0C3)
let amber = Color(0xFFD078)
let orchid = Color(0xE784EB)
struct Source: Identifiable {
  let id: String, name: String, color: Color
  init(_ key: String, _ name: String, _ color: Color) {
    id = "path:" + key
    self.name = name
    self.color = color
  }
}
let hills = [
  Source("claude-transcripts", "Claude history", purple), Source("uv", "uv cache", sky),
  Source("trash", "Trash", orchid), Source("claude-scratch", "Claude scratch", amber),
  Source("npm", "npm cache", jade),
]
let sources =
  hills + [
    Source("codex-sessions", "Codex history", Color(0xC297ED)),
    Source("user-temp", "System temp", Color(0x93A0B8)), Source("pip", "pip cache", jade),
    Source("playwright", "Playwright", sky), Source("pnpm", "pnpm", amber),
    Source("puppeteer", "Puppeteer", orchid), Source("homebrew", "Homebrew", purple),
    Source("xcode-derived-data", "Derived Data", sky), Source("downloads", "Downloads", Color.gray),
  ]
func sourceName(_ k: String) -> String {
  sources.first { $0.id == k }?.name
    ?? k.replacingOccurrences(of: "path:", with: "").replacingOccurrences(of: "-", with: " ")
    .capitalized
}
func line(_ pts: [CGPoint]) -> Path {
  var p = Path()
  guard let start = pts.first else { return p }
  p.move(to: start)
  for i in pts.indices.dropFirst() {
    let a = pts[i - 1]
    let b = pts[i]
    let dx = (b.x - a.x) * 0.38
    p.addCurve(to: b, control1: .init(x: a.x + dx, y: a.y), control2: .init(x: b.x - dx, y: b.y))
  }
  return p
}
func plot(
  _ ctx: inout GraphicsContext, _ s: CGSize, _ vals: [Double?], _ top: Double, _ tint: Color,
  _ muted: Bool, _ contours: Bool, _ cursor: Int?
) {
  let w = s.width
  let h = s.height
  let dx = w / CGFloat(max(1, vals.count - 1))
  var pieces = [[CGPoint]]()
  var pts = [CGPoint]()
  for (i, v) in vals.enumerated() {
    if let v {
      pts.append(CGPoint(x: CGFloat(i) * dx, y: h - (h - 3) * v / top))
    } else if !pts.isEmpty {
      pieces.append(pts)
      pts = []
    }
  }
  if !pts.isEmpty { pieces.append(pts) }
  ctx.drawLayer { c in
    c.opacity = muted ? 0.10 : 1
    for points in pieces {
      guard let a = points.first, let b = points.last else { continue }
      if points.count == 1 {
        c.fill(
          Path(ellipseIn: CGRect(x: a.x - 2, y: a.y - 2, width: 4, height: 4)), with: .color(tint))
        continue
      }
      let ridge = line(points)
      var fill = ridge
      fill.addLine(to: .init(x: b.x, y: h))
      fill.addLine(to: .init(x: a.x, y: h))
      fill.closeSubpath()
      let gradient = Gradient(colors: [
        tint.opacity(contours ? 0.36 : 0.72), tint.opacity(contours ? 0.045 : 0.04),
      ])
      c.fill(
        fill,
        with: .linearGradient(
          gradient, startPoint: .init(x: 0, y: points.map(\.y).min() ?? 0),
          endPoint: .init(x: 0, y: h + 1)))
      if contours {
        c.drawLayer { inner in
          inner.clip(to: fill)
          for i in 1...4 {
            let y = CGFloat(i) * 5
            inner.stroke(
              ridge.applying(.init(translationX: 0, y: y)), with: .color(tint.opacity(0.20)),
              lineWidth: 0.65)
          }
        }
      }
      if contours {
        c.stroke(
          ridge, with: .color(tint.opacity(0.115)),
          style: StrokeStyle(lineWidth: 6, lineCap: .round))
      }
      c.stroke(
        ridge, with: .color(tint),
        style: StrokeStyle(lineWidth: contours ? 1.9 : 1.6, lineCap: .round))
    }
  }
  if !muted, let i = cursor, vals.indices.contains(i), let v = vals[i] {
    let rect = CGRect(
      x: CGFloat(i) * dx - 3.8, y: h - (h - 3) * v / top - 3.8, width: 7.6, height: 7.6)
    ctx.fill(Path(ellipseIn: rect), with: .color(tint))
    ctx.stroke(Path(ellipseIn: rect), with: .color(.white), lineWidth: 1.6)
  }
}
struct Landscape: View {
  @ObservedObject var m: Store
  @Local var hover: Int?
  @Local var pin: Int?
  var times: [Int] { Array(m.data.times.suffix(m.count)) }
  var cursor: Int? {
    guard let i = hover ?? pin, times.indices.contains(i) else { return nil }
    return i
  }
  var t: Int { cursor.map { times[$0] } ?? m.data.run }
  var high: Double {
    let peak = hills.flatMap { src in times.compactMap { m.data.values[src.id]?[$0] } }.max() ?? 1
    return max(4, ceil(peak / 4) * 4)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        Text("Space used by source").font(.system(size: 16, weight: .semibold))
        Text((cursor == nil ? "Latest · " : "") + dateText(t)).font(.callout.monospaced())
          .foregroundStyle(.secondary)
        Spacer()
        if pin != nil { Button("Latest") { pin = nil }.buttonStyle(.link) }
        Picker("Scans", selection: $m.count) {
          ForEach([12, 24, 48], id: \.self) { i in Text("\(i) scans").tag(i) }
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
      }
      HStack(spacing: 10) {
        ForEach(hills) { src in
          Button {
            m.focus = m.focus == src.id ? nil : src.id
          } label: {
            HStack(alignment: .top, spacing: 6) {
              Circle().fill(src.color).frame(width: 8, height: 8).padding(.top, 4)
              VStack(alignment: .leading, spacing: 3) {
                Text(src.name).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Text(gb(m.data.values[src.id]?[t])).font(
                  .system(size: 16, weight: .semibold, design: .monospaced)
                ).monospacedDigit()
              }
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
          }.buttonStyle(.plain).opacity(m.focus == nil || m.focus == src.id ? 1 : 0.48).help(
            "Isolate \(src.name) or return to all five sources")
        }
      }
      HStack(spacing: 9) {
        VStack(alignment: .trailing, spacing: 0) {
          ForEach([4, 3, 2, 1, 0], id: \.self) { n in
            Text(String(format: "%.0f", high * Double(n) / 4) + (n == 4 ? " GB" : "")).font(
              .caption.monospaced()
            ).foregroundStyle(.secondary)
            if n > 0 { Spacer() }
          }
        }.frame(width: 37, alignment: .trailing)
        Canvas { c, canvas in
          // Reserve space for full endpoint dots at both edges and on the zero line.
          c.translateBy(x: 5, y: 5)
          let s = CGSize(width: max(1, canvas.width - 10), height: max(1, canvas.height - 10))
          for i in 0...4 {
            let y = s.height * Double(i) / 4
            c.stroke(
              line([CGPoint(x: 0, y: y), CGPoint(x: s.width, y: y)]),
              with: .color(.primary.opacity(0.115)),
              style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
          }
          let scale = high
          let dates = times
          for src in hills.sorted(by: { $0.id != m.focus && $1.id == m.focus }) {
            plot(
              &c, s, dates.map { m.data.values[src.id]?[$0] }, scale, src.color,
              m.focus != nil && m.focus != src.id, true, cursor)
          }
          if cursor == nil {
            for src in hills where m.focus == nil || m.focus == src.id {
              if let value = m.data.values[src.id]?[t] {
                let y = s.height - (s.height - 3) * value / scale
                let dot = Path(
                  ellipseIn: CGRect(x: s.width - 3.25, y: y - 3.25, width: 6.5, height: 6.5))
                c.fill(dot, with: .color(src.color))
                c.stroke(dot, with: .color(Color(0x1A1A21)), lineWidth: 1.2)
              }
            }
          }
          if let i = cursor {
            let x = s.width * Double(i) / Double(max(1, dates.count - 1))
            c.stroke(
              line([.init(x: x, y: 0), .init(x: x, y: s.height)]),
              with: .color(.primary.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
          }
        }.contentShape(Rectangle()).overlay {
          GeometryReader { g in
            Color.clear.contentShape(Rectangle())
              .onContinuousHover { phase in
                switch phase {
                case .active(let p): hover = index(p.x - 5, g.size.width - 10)
                case .ended: hover = nil
                }
              }.onTapGesture { p in
                let i = index(p.x - 5, g.size.width - 10)
                pin = pin == i ? nil : i
              }
          }
        }.accessibilityLabel("Occupied storage per scan, common scale up to \(Int(high)) GB")
      }.frame(height: 156)
      HStack {
        Text(times.first.map { dateText($0, "d MMM") } ?? "").font(.caption.monospaced())
        Spacer()
        Text("One point per scan  ·  Gaps are unmeasured  ·  Select a source to isolate it")
        Spacer()
        Text(dateText(m.data.run, "d MMM")).font(.caption.monospaced())
      }.font(.caption).foregroundStyle(.secondary).padding(.leading, 45)
    }.padding(18).background(
      Color(0x1A1A21), in: RoundedRectangle(cornerRadius: 16)
    )
    .overlay(RoundedRectangle(cornerRadius: 16).stroke(.primary.opacity(0.1), lineWidth: 0.7))
    .onChange(of: m.count) {
      pin = nil
      hover = nil
    }
  }
  func index(_ x: CGFloat, _ width: CGFloat) -> Int {
    max(
      0, min(times.count - 1, Int((x / max(width, 1) * Double(max(0, times.count - 1))).rounded())))
  }
}

struct Growth: View {
  @ObservedObject var m: Store
  @Local var pos: Int?
  @Local var mode = 1
  @Local var locked: Int?
  var dates: [Int] { Array(m.data.times.suffix(m.count)) }
  var index: Int { min(max(0, pos ?? locked ?? dates.count - 1), max(0, dates.count - 1)) }
  var scale: Double {
    max(
      5,
      ceil(
        (sources.flatMap { src in dates.compactMap { m.data.values[src.id]?[$0] } }.max() ?? 1) / 5)
        * 5)
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Text("What changed?").font(.largeTitle.bold())
        Spacer()
        Picker("View", selection: $mode) {
          Text("Size").tag(0)
          Text("Change").tag(1)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 154)
        Picker("Range", selection: $m.count) {
          ForEach([12, 24, 48], id: \.self) { n in Text("\(n) scans").tag(n) }
        }.labelsHidden().fixedSize()
      }
      Text(
        mode == 0
          ? "Each row uses the same 0–\(Int(scale)) GB scale. Gaps mean the scanner couldn’t measure that source."
          : "Each column compares consecutive scans. Amber shows growth, blue shows a decrease and a dash means data is missing."
      ).foregroundStyle(.secondary)
      HStack {
        Text("Source").frame(width: 138, alignment: .leading)
        Text(dateText(dates[0], "d MMM")).font(.callout.monospaced()).foregroundStyle(.secondary)
        Spacer()
        if locked != nil { Button("Reset") { locked = nil }.buttonStyle(.link) }
        Text(dateText(dates[index])).font(.callout.monospaced()).fontWeight(.medium)
        Text("Used").frame(width: 96, alignment: .trailing)
        Text("Change").frame(width: 90, alignment: .trailing)
      }.font(.callout).foregroundStyle(.secondary)
      Divider()
      VStack(spacing: 0) {
        ForEach(sources) { src in row(src) }
      }
      Text(
        "Click a column to keep it selected. Each point is one scan, regardless of elapsed time. Occupied space can include shared files."
      ).font(.callout).foregroundStyle(.secondary)
    }.onChange(of: m.count) {
      locked = nil
      pos = nil
    }
  }
  func row(_ src: Source) -> some View {
    let ts = dates
    let maxY = scale
    let i = index
    let series = ts.map { m.data.values[src.id]?[$0] }
    let v = series[i]
    let prior = i > 0 ? series[i - 1] : nil
    return HStack {
      HStack(spacing: 8) {
        if mode == 0 { Circle().fill(src.color).frame(width: 8, height: 8) }
        Text(src.name).fontWeight(.medium)
      }.frame(width: 138, alignment: .leading)
      GeometryReader { g in
        Canvas { c, s in
          let dx = s.width / CGFloat(ts.count)
          if mode == 0 {
            c.translateBy(x: dx / 2, y: 0)
            plot(
              &c, .init(width: s.width - dx, height: s.height), series, maxY, src.color, false,
              false, i)
            c.translateBy(x: -dx / 2, y: 0)
          } else {
            for j in ts.indices {
              let area = CGRect(
                x: CGFloat(j) * dx + 1, y: 4, width: max(1, dx - 2), height: s.height - 8)
              if j > 0, let a = series[j - 1], let b = series[j] {
                let d = b - a
                let fill =
                  abs(d) < 0.001
                  ? Color.secondary.opacity(0.12)
                  : (d > 0 ? amber : sky).opacity(min(1, 0.32 + sqrt(abs(d) / 5)))
                c.fill(Path(roundedRect: area, cornerRadius: 3), with: .color(fill))
                if dx > 13, abs(d) > 0.05 {
                  c.draw(
                    Text(d > 0 ? "+" : "−").font(.caption.weight(.semibold)).foregroundColor(
                      abs(d) >= 0.48 ? Color(0x121218) : .primary),
                    at: CGPoint(x: area.midX, y: area.midY))
                }
              } else {
                c.draw(
                  Text("–").font(.caption).foregroundColor(.secondary),
                  at: CGPoint(x: area.midX, y: area.midY))
              }
            }
          }
          c.fill(
            Path(
              roundedRect: CGRect(x: dx * CGFloat(i), y: 0, width: dx, height: s.height),
              cornerRadius: 3), with: .color(.primary.opacity(0.075)))
        }.contentShape(Rectangle()).onContinuousHover { phase in
          switch phase {
          case .active(let p): pos = Int(p.x / max(1, g.size.width) * Double(ts.count))
          case .ended: pos = nil
          }
        }.onTapGesture { p in locked = Int(p.x / max(1, g.size.width) * Double(ts.count)) }
      }.frame(height: 35)
      Text(gb(v)).font(.body.monospaced()).lineLimit(1).minimumScaleFactor(0.85).frame(
        width: 96, alignment: .trailing)
      Text(v != nil && prior != nil ? delta(v! - prior!) : "—").font(.body.monospaced()).lineLimit(
        1
      ).minimumScaleFactor(0.85).frame(
        width: 90, alignment: .trailing
      ).foregroundStyle(.secondary)
    }.monospacedDigit().frame(height: 42).overlay(alignment: .bottom) { Divider().opacity(0.5) }
  }
}
