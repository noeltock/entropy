import SwiftUI

@main struct Entropy: App {
  init() { NSApplication.shared.appearance = NSAppearance(named: .darkAqua) }
  @StateObject var m = Store()
  var body: some Scene {
    Window("Entropy", id: "main") {
      Shell(m: m).preferredColorScheme(.dark).task { m.load() }
    }.defaultSize(width: 1150, height: 886).commands {
      CommandGroup(replacing: .newItem) {}
      CommandMenu("Agents") {
        Button("Copy CLI status command") {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(Store.helper + " status", forType: .string)
        }
        Button("Review selection…") { m.plan = true }
          .disabled(m.selected.isEmpty || m.working || m.measuring || !m.problem.isEmpty)
      }
      CommandMenu("Navigate") {
        ForEach(Array(Page.allCases.enumerated()), id: \.offset) { i, p in
          Button(p.rawValue) { m.go(p) }.keyboardShortcut(KeyEquivalent(Character(String(i + 1))))
        }
        Divider()
        Button("Reload saved scan") { m.load() }.keyboardShortcut("r").disabled(
          m.working || m.measuring)
        Button("Scan Mac…") { m.confirming = true }.keyboardShortcut(
          "r", modifiers: [.command, .shift]
        ).disabled(m.working || m.measuring)
      }
    }
  }
}
enum Neon {
  static let base = Color(0x121218)
  static let sidebar = Color(0x1C1C22)
  static let accent = Color(0x8057D6)
  static let highlight = Color(0xBBA4FF)
}

// Pixel-aligned optical master at 24 points. The detached counters are solid here.
struct Brand: View {
  var body: some View {
    HStack(spacing: 10) {
      Canvas { c, _ in
        var body = Path()
        body.move(to: CGPoint(x: 1, y: 1))
        for point in [
          CGPoint(x: 8, y: 1), CGPoint(x: 8, y: 8), CGPoint(x: 16, y: 8),
          CGPoint(x: 16, y: 16), CGPoint(x: 23, y: 16), CGPoint(x: 23, y: 23),
          CGPoint(x: 9, y: 23),
        ] { body.addLine(to: point) }
        body.addArc(
          center: CGPoint(x: 9, y: 15), radius: 8, startAngle: .degrees(90),
          endAngle: .degrees(180), clockwise: false)
        body.closeSubpath()
        let filament = Gradient(colors: [
          Color(0xFF9C81), Color(0xFF4D5F), Color(0xFF5283), orchid, purple,
        ])
        c.stroke(
          body,
          with: .linearGradient(
            filament, startPoint: CGPoint(x: 1, y: 4),
            endPoint: CGPoint(x: 23, y: 20)), style: StrokeStyle(lineWidth: 2, lineJoin: .round))
        c.fill(
          Path(roundedRect: CGRect(x: 12, y: 0, width: 5, height: 5), cornerRadius: 0.75),
          with: .color(amber))
        c.fill(
          Path(roundedRect: CGRect(x: 19, y: 9, width: 5, height: 5), cornerRadius: 0.75),
          with: .color(jade))
      }.frame(width: 24, height: 24).accessibilityHidden(true)
      Text("Entropy").font(.system(size: 19, weight: .semibold))
    }.frame(height: 32)
  }
}

struct Shell: View {
  @ObservedObject var m: Store
  @Local var searching = false
  @FocusState var typing: Bool
  @Environment(\.scenePhase) var phase
  var body: some View {
    NavigationSplitView {
      VStack(alignment: .leading, spacing: 0) {
        Brand().padding(.leading, 10).padding(.top, 7).padding(.bottom, 16)
        ForEach([Page.review, .growth, .receipts]) { p in nav(p) }
        Text("Inspect").font(.callout.weight(.semibold)).foregroundStyle(.secondary).padding(
          .leading, 12
        ).padding(.top, 22).padding(.bottom, 6)
        ForEach([Page.files, .trees, .process, .held]) { p in nav(p) }
        Spacer()
        if !m.raw.isEmpty {
          Button("Full scan report") { m.report = true }.buttonStyle(.link).padding(10)
        }
        HStack(spacing: 9) {
          Image(systemName: "laptopcomputer").font(.title2)
          VStack(alignment: .leading, spacing: 3) {
            Text("This Mac").fontWeight(.medium)
            Text(m.working ? "Scanning…" : m.data.run == 0 ? "No saved scan" : dateText(m.data.run))
              .font(.system(size: 10.5, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.9)
              .foregroundStyle(.secondary)
          }
          Spacer()
          Button {
            m.load()
          } label: {
            Image(systemName: "arrow.clockwise")
          }.buttonStyle(.plain).help("Reload saved scan (⌘R)").disabled(m.working || m.measuring)
        }.padding(10).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
      }.padding(.horizontal, 10).padding(.bottom, 9).background(Neon.sidebar.ignoresSafeArea())
        .navigationSplitViewColumnWidth(
          min: 185, ideal: 204, max: 245)
    } detail: {
      VStack(spacing: 0) {
        if searching {
          HStack {
            Image(systemName: "magnifyingglass")
            TextField("Search names, IDs, paths and owners", text: $m.query).focused($typing)
              .textFieldStyle(.plain)
            Button("Done") {
              searching = false
              m.query = ""
            }.keyboardShortcut(.cancelAction)
          }.padding(14).background(Neon.sidebar)
          Divider()
        }
        if !m.problem.isEmpty {
          Label(m.problem, systemImage: "exclamationmark.triangle").frame(
            maxWidth: .infinity, alignment: .leading
          ).padding().background(.orange.opacity(0.1))
        }
        ScrollView {
          Group {
            if m.page == .receipts && m.query.isEmpty {
              Receipts(m: m)
            } else if m.data.run == 0 {
              ContentUnavailableView(
                "Scan this Mac", systemImage: "internaldrive",
                description: Text(
                  "Use the bundled Entropy scanner to measure local storage, or explore past audits in Receipts."
                ))
            } else if !m.query.isEmpty {
              Inventory(m: m)
            } else {
              switch m.page {
              case .review: Review(m: m)
              case .growth: Growth(m: m)
              case .trees: TreeMap(m: m)
              default: Inventory(m: m)
              }
            }
          }.padding(.horizontal, 30).padding(.top, 18).padding(.bottom, 28).frame(
            maxWidth: 1220, alignment: .leading
          ).frame(maxWidth: .infinity)
        }.id(m.query.isEmpty ? m.page.rawValue : "search")
        if m.data.run != 0 && m.page != .receipts {
          Divider()
          HStack(spacing: 12) {
            if m.working {
              ProgressView().controlSize(.small)
              Text("Scanning with Entropy…")
            } else if m.chosen.isEmpty {
              Image(systemName: "info.circle")
              Text("Review first. Moving a cache to Trash requires confirmation.").font(.callout)
            } else {
              Text("\(m.selected.count) selected").fontWeight(.semibold)
              Button("Clear selection") { m.chosen = [] }.buttonStyle(.link)
            }
            Spacer()
            Button("Review plan…") { m.plan = true }.tint(Neon.accent).keyboardShortcut(
              .return, modifiers: .command
            )
            .buttonStyle(.borderedProminent).disabled(
              m.selected.isEmpty || m.working || m.measuring || !m.problem.isEmpty)
          }.foregroundStyle(.secondary).padding(.horizontal, 24).padding(.vertical, 12)
        }
      }.background(Neon.base.ignoresSafeArea()).navigationTitle(m.page.rawValue)
        .toolbar {
          ToolbarItemGroup {
            Button {
              searching.toggle()
              if !searching { m.query = "" } else { DispatchQueue.main.async { typing = true } }
            } label: {
              Label("Search", systemImage: "magnifyingglass")
            }.keyboardShortcut("k").help("Search all scan items (⌘K)")
            Button {
              m.confirming = true
            } label: {
              Label("Scan Mac", systemImage: "arrow.triangle.2.circlepath").labelStyle(
                .titleAndIcon)
            }.disabled(m.working || m.measuring).help("Start a new local scan")
          }
        }
    }.tint(Neon.accent).preferredColorScheme(.dark).navigationSplitViewStyle(.balanced).frame(
      minWidth: 990, minHeight: 650
    )
    .onChange(of: phase) {
      if phase == .active && !m.plan && !m.working && !m.measuring && m.detail == nil { m.load() }
    }
    .onChange(of: m.page) {
      searching = false
      m.query = ""
    }
    .sheet(item: $m.detail) { r in Evidence(m: m, row: r).preferredColorScheme(.dark) }
    .sheet(isPresented: $m.plan) { Plan(m: m).preferredColorScheme(.dark) }
    .sheet(isPresented: $m.report) {
      VStack(alignment: .leading, spacing: 14) {
        Text("Full scan report").font(.title2.bold())
        ScrollView([.horizontal, .vertical]) {
          Text(m.raw).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
            .fixedSize()
        }
        HStack {
          Spacer()
          Button("Done") { m.report = false }.keyboardShortcut(.cancelAction)
        }
      }.padding(24).frame(width: 860, height: 570)
    }
    .alert("Scan this Mac?", isPresented: $m.confirming) {
      Button("Cancel", role: .cancel) {}
      Button("Scan") { m.scan() }
    } message: {
      Text(
        "Runs the bundled Entropy scanner locally. It updates scan history and clears the current selection. Docker and GitHub CLI checks are excluded. No cleanup runs."
      )
    }
  }
  func nav(_ p: Page) -> some View {
    let active = p == m.page
    return Button {
      m.go(p)
    } label: {
      HStack(spacing: 10) {
        Image(systemName: p.glyph).font(.system(size: 15)).foregroundStyle(
          active ? Neon.highlight : .primary
        ).frame(width: 19)
        Text(p.rawValue).font(.system(size: 14, weight: active ? .semibold : .regular))
        Spacer()
        let n = p == .trees ? m.data.rows.filter(\.tree).count : m.list(p).count
        if n > 0 {
          Text("\(n)").font(.system(size: 12, weight: .medium, design: .monospaced))
            .foregroundStyle(.secondary)
        }
      }.padding(.horizontal, 11).frame(height: 34).contentShape(Rectangle()).background(
        purple.opacity(active ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 9)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 9).stroke(
          purple.opacity(active ? 0.29 : 0), lineWidth: 0.8))
    }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
  }
}
