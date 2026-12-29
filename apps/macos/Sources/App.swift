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
        Button("Selection…") { m.plan = true }
          .disabled(m.selected.isEmpty || m.working || m.measuring || !m.problem.isEmpty)
      }
      CommandMenu("Navigate") {
        ForEach(
          Array(Page.allCases.filter { $0 != .overview }.prefix(9).enumerated()), id: \.offset
        ) { i, p in
          Button(p.rawValue) { m.go(p) }.keyboardShortcut(KeyEquivalent(Character(String(i + 1))))
        }
        Button("This Mac") { m.go(.overview) }.keyboardShortcut("0")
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
  @Environment(\.accessibilityReduceMotion) private var reduced
  @Local var searching = false
  @FocusState var typing: Bool
  @Environment(\.scenePhase) var phase
  var body: some View {
    NavigationSplitView {
      ScrollView {
        VStack(alignment: .leading, spacing: 0) {
          Brand().padding(.leading, 10).padding(.top, 7).padding(.bottom, 16)
          nav(.overview)
          section("Storage", [.files, .atlas, .footprint, .trees, .orb])
          section("Activity", [.changes, .growth, .regrowth, .process])
          section("Cleanup", [.review, .held, .receipts])
          Spacer()
          if !m.raw.isEmpty {
            Button("Full scan report") { m.report = true }.buttonStyle(.link).padding(10)
          }
          HStack(spacing: 9) {
            Image(systemName: "laptopcomputer").font(.title2)
            VStack(alignment: .leading, spacing: 3) {
              Text("Saved scan").fontWeight(.medium)
              Text(
                m.working ? "Scanning…" : m.data.run == 0 ? "No saved scan" : dateText(m.data.run)
              )
              .font(.system(size: 10.5)).lineLimit(1).minimumScaleFactor(0.9)
              .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
              m.load()
            } label: {
              Image(systemName: "arrow.clockwise")
            }.buttonStyle(.plain).help("Reload saved scan (⌘R)").disabled(m.working || m.measuring)
          }.padding(10).background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        }.padding(.horizontal, 10).padding(.bottom, 9)
      }.background(Neon.sidebar.ignoresSafeArea())
        .navigationSplitViewColumnWidth(
          min: 185, ideal: 204, max: 245)
    } detail: {
      VStack(spacing: 0) {
        if let receipt = m.lastMove {
          HStack {
            Label(
              gb(Double(receipt.kib) * 1024 / 1e9) + " moved to Trash",
              systemImage: "checkmark.circle.fill"
            ).foregroundStyle(jade)
            Spacer()
            Button("Open Trash") { NSWorkspace.shared.open(home.appendingPathComponent(".Trash")) }
            Button("Receipt") {
              m.go(.receipts)
              m.lastMove = nil
            }
            Button {
              m.lastMove = nil
            } label: {
              Image(systemName: "xmark")
            }.accessibilityLabel("Dismiss")
          }.padding(12)
        }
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
          Notice(title: "Scan unavailable", message: m.problem) {
            Button("Reload") { m.load() }.disabled(m.working || m.measuring)
          }.padding(.horizontal, 24).padding(.top, 12)
        } else if m.completedScan == m.data.run && !m.raw.isEmpty {
          HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(jade)
            Text("Scan complete").fontWeight(.medium)
            Text("\(m.data.rows.count) items · \(m.data.picks.count) recommended")
              .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            Spacer()
            Button("View report") { m.report = true }
            Button {
              m.completedScan = nil
            } label: {
              Image(systemName: "xmark").frame(width: 22, height: 22)
            }.buttonStyle(.plain).accessibilityLabel("Dismiss scan summary")
          }.padding(.vertical, 10).padding(.horizontal, 14)
            .background(jade.opacity(0.065), in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 24).padding(.top, 12)
        }
        if m.page != .overview && m.query.isEmpty {
          HStack {
            Button("This Mac") { m.go(.overview) }.buttonStyle(.link).keyboardShortcut("[")
            Image(systemName: "chevron.right").font(.caption2)
            if let source = m.atlasOrigin {
              Button(source.scope ?? source.page.rawValue) { m.backToSource() }.buttonStyle(.link)
              Image(systemName: "chevron.right").font(.caption2)
              Text(m.page.rawValue)
            } else if let scope = m.storageScope {
              Button("Storage") { m.go(.files) }.buttonStyle(.link)
              Image(systemName: "chevron.right").font(.caption2)
              Text(scope)
            } else {
              Text(m.page.rawValue)
            }
            Spacer()
            if !m.page.diagnostic, let age = elapsed(m.data.run) {
              Text("Scanned " + age).monospacedDigit()
            }
          }.font(.callout).foregroundStyle(.secondary).padding(.horizontal, 30).padding(.top, 12)
        }
        ScrollView {
          Group {
            if m.page == .overview && m.query.isEmpty {
              Overview(m: m)
            } else if m.page.diagnostic && m.query.isEmpty {
              Inspector(m: m, page: m.page).id(m.page)
            } else if m.working && m.data.run == 0 {
              ProgressView("Scanning this Mac…").frame(maxWidth: .infinity).padding(.top, 80)
            } else if m.page == .receipts && m.query.isEmpty {
              Receipts(m: m)
            } else if m.data.run == 0 {
              ContentUnavailableView(
                "Scan this Mac", systemImage: "internaldrive",
                description: Text(
                  "Check your storage and running processes. Your first scan creates a local history."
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
          .transition(
            reduced
              ? .identity
              : .opacity.combined(
                with: .scale(
                  scale: m.chartOrigin == nil ? 0.99 : 0.94, anchor: m.chartOrigin ?? .center)))
        if !m.chosen.isEmpty && m.page != .overview && !m.page.diagnostic && m.data.run != 0
          && (m.page != .receipts || m.working)
        {
          Divider()
          HStack(spacing: 12) {
            if m.working {
              ProgressView().controlSize(.small)
              Text("Scanning with Entropy…")
            } else if m.chosen.isEmpty {
              Image(systemName: "info.circle")
              Text("Select items to copy a request for your agent.").font(.callout)
            } else {
              Text("\(m.selected.count) selected").fontWeight(.semibold)
              Button("Clear selection") { m.chosen = [] }.buttonStyle(.link)
            }
            Spacer()
            Button("Selection…") { m.plan = true }.tint(Neon.accent).keyboardShortcut(
              .return, modifiers: .command
            )
            .buttonStyle(.borderedProminent).disabled(
              m.selected.isEmpty || m.working || m.measuring || !m.problem.isEmpty)
          }.foregroundStyle(.secondary).padding(.horizontal, 24).padding(.vertical, 12)
        }
      }.animation(reduced ? nil : .easeOut(duration: 0.22), value: m.page).background(
        Neon.base.ignoresSafeArea()
      ).navigationTitle(m.page.rawValue)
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
      minWidth: 990, minHeight: 696
    )
    .onChange(of: phase) {
      if phase == .active && !m.confirming && !m.report && !m.plan && !m.working && !m.measuring
        && m.detail == nil && m.cleanTarget == nil
      {
        m.load()
      }
    }
    .onChange(of: m.page) {
      if m.page != .overview { m.completedScan = nil }
      searching = false
      m.query = ""
    }
    .sheet(item: $m.cleanTarget) { row in QuickClean(m: m, row: row).preferredColorScheme(.dark) }
    .sheet(
      item: $m.detail,
      onDismiss: {
        if let row = m.pendingClean {
          m.pendingClean = nil
          m.cleanTarget = row
        }
      }
    ) { r in Evidence(m: m, row: r).preferredColorScheme(.dark) }
    .sheet(isPresented: $m.plan) { Plan(m: m).preferredColorScheme(.dark) }
    .sheet(isPresented: $m.report) {
      ScanReport(text: m.raw, run: m.data.run) { m.report = false }
    }
    .sheet(isPresented: $m.confirming) {
      ScanDialog(selectionCount: m.selected.count) { proceed in
        m.confirming = false
        if proceed {
          searching = false
          m.query = ""
          m.scan()
        }
      }
    }
  }
  func section(_ title: String, _ pages: [Page]) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title).font(.callout.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 12)
        .padding(.top, 16).padding(.bottom, 6)
      ForEach(pages) { p in nav(p) }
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
        let n =
          p == .review
          ? m.data.rows.filter(Cleanup.candidate).count
          : p == .files && m.storageScope != nil
            ? 0 : p == .trees ? m.data.rows.filter(\.tree).count : m.list(p).count
        if n > 0 {
          Text("\(n)").font(.system(size: 12, weight: .medium))
            .foregroundStyle(.secondary)
        }
      }.padding(.horizontal, 11).frame(height: 34).contentShape(Rectangle()).background(
        purple.opacity(active ? 0.15 : 0), in: RoundedRectangle(cornerRadius: 9)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 9).stroke(
          purple.opacity(active ? 0.29 : 0), lineWidth: 0.8))
    }.buttonStyle(.plain).focusEdge(active).accessibilityAddTraits(active ? .isSelected : [])
  }
}
