import SwiftUI

struct Review: View {
  @ObservedObject var m: Store
  var body: some View {
    VStack(alignment: .leading, spacing: 21) {
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 5) {
          HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(gb(m.free)).font(.system(size: 34, weight: .semibold, design: .monospaced))
              .monospacedDigit()
            Text("free now").font(.system(size: 21, weight: .medium)).foregroundStyle(.secondary)
          }
          if let top = m.data.changes.first, top.1 > 0.001 {
            Text("\(sourceName(top.0)) grew by \(gb(top.1)) between the last two scans.")
              .foregroundStyle(.secondary)
          }
        }
        Spacer()
        Button {
          m.go(.growth)
        } label: {
          Label("Explore growth", systemImage: "chart.xyaxis.line")
        }.controlSize(.large)
      }
      Landscape(m: m)
      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Text("Recommended").font(.title2.weight(.semibold))
          Spacer()
          Text("Saved scan · \(dateText(m.data.run))").font(
            .system(size: 11.5, design: .monospaced)
          ).foregroundStyle(.secondary)
        }
        if m.data.picks.isEmpty {
          Text("No measured cache met Entropy’s recommendation checks.").foregroundStyle(.secondary)
            .padding(.vertical, 10)
        }
        ForEach(m.data.picks) { r in ItemView(m: m, row: r) }
      }
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text("Needs a closer look").font(.title2.weight(.semibold))
          Spacer()
          Button("All storage") { m.go(.files) }.buttonStyle(.plain).foregroundStyle(
            Color(0xBBA4FF))
        }
        ForEach(
          Array(
            m.data.rows.filter {
              !$0.locked && $0.rank == nil
                && ($0.key == "path:claude-scratch" || $0.tree || $0.key == "path:playwright")
            }.sorted { priority($0) < priority($1) }.prefix(3))
        ) { r in ItemView(m: m, row: r) }
      }
      HStack(spacing: 10) {
        Image(systemName: "lock.shield").font(.title2)
        Text(
          "Protected items stay out of the plan. Active sessions and shared files need separate checks."
        )
        Spacer()
        Button("See protected") { m.go(.held) }.fixedSize()
      }.foregroundStyle(.secondary)
    }
  }
  func priority(_ r: Row) -> Double {
    r.key == "path:claude-scratch" ? -1000 : r.tree ? -1 - (r.size ?? 0) : 0
  }
}

struct ItemView: View {
  @ObservedObject var m: Store
  let row: Row
  @Local var over = false
  var col: Color {
    row.held
      ? .secondary
      : row.tree ? purple : row.key.contains("scratch") ? amber : row.rank != nil ? jade : sky
  }
  var body: some View {
    HStack(spacing: 11) {
      if !row.locked {
        Toggle(
          "Select \(row.title)",
          isOn: Binding(get: { m.chosen.contains(row.id) }, set: { _ in m.toggle(row) })
        ).toggleStyle(.checkbox).labelsHidden()
      } else {
        Image(systemName: row.runtime && !row.held ? "eye" : "lock").foregroundStyle(.secondary)
          .frame(width: 15)
      }
      Button {
        m.detail = row
      } label: {
        HStack(spacing: 12) {
          Image(systemName: row.glyph).font(.system(size: 17, weight: .medium)).foregroundStyle(col)
            .frame(width: 34, height: 34).background(
              col.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
          VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
              Text(row.title).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
              if row.ref != "-" {
                Text(row.ref).font(.caption.monospaced()).foregroundStyle(.secondary).help(
                  "Agent row ID for scan " + String(m.data.run))
              }
            }
            if let time = row.modifiedAt, let age = elapsed(time) {
              Text("Modified " + age).font(.caption.monospaced()).foregroundStyle(.secondary).help(
                "Latest observed folder or file modification · " + dateText(time))
            }
            Text(row.why).font(.callout).foregroundStyle(.secondary).lineLimit(2)
              .multilineTextAlignment(.leading)
          }
          Spacer(minLength: 6)
          if let series = m.data.values[row.key], !row.runtime {
            let vals = m.data.times.suffix(20).map { series[$0] }
            Canvas { c, s in
              plot(
                &c, s, vals, max(0.001, vals.compactMap { $0 }.max() ?? 1), col, false, false, nil)
            }.frame(width: 80, height: 26).help("Individual trend across 20 scans")
          }
          VStack(alignment: .trailing, spacing: 3) {
            Text(gb(row.bound ?? row.size)).font(
              .system(size: 13, weight: .medium, design: .monospaced)
            ).lineLimit(1).minimumScaleFactor(0.85)
            Text(
              row.bound != nil
                ? "upper limit"
                : row.runtime ? (row.key.hasPrefix("proc:") ? "memory" : "status") : "on disk"
            ).foregroundStyle(.secondary).font(.caption)
          }.frame(width: 90, alignment: .trailing)
          Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(
            .tertiary)
        }.contentShape(Rectangle())
      }.buttonStyle(.plain)
    }.padding(.horizontal, 9).padding(.vertical, 10).background(
      m.chosen.contains(row.id)
        ? Neon.highlight.opacity(0.11) : Color.primary.opacity(over ? 0.055 : 0),
      in: RoundedRectangle(cornerRadius: 9)
    ).focusEdge(m.chosen.contains(row.id)).onHover { over = $0 }
      .overlay(alignment: .bottom) { Divider().padding(.leading, 35) }
  }
}
struct Inventory: View {
  @ObservedObject var m: Store
  var desc: String {
    switch m.page {
    case .files:
      "The figures show occupied space. Shared files, nested folders and partial measurements can reduce what you get back."
    case .trees:
      "Review each checkout before removing it. Clean, pushed branches can still contain unique ignored files."
    case .held: "These items stay outside the plan. Open a row to see what protected it."
    default:
      "Memory is separate from disk. Check session ownership before stopping any server. This view is read-only."
    }
  }
  var body: some View {
    let all =
      m.query.isEmpty
      ? m.list(m.page)
      : m.data.rows.filter { r in
        ([r.title, r.key, r.ref, r.owner, r.category] + r.paths).contains {
          $0.localizedCaseInsensitiveContains(m.query)
        }
      }
    VStack(alignment: .leading, spacing: 12) {
      Text(m.query.isEmpty ? (m.storageScope ?? m.page.rawValue) : "Search results").font(
        .largeTitle.bold())
      Text(m.query.isEmpty ? desc : "\(all.count) matches across the saved scan").foregroundStyle(
        .secondary)
      if m.query.isEmpty && (m.page == .files || m.page == .held) {
        let sorted = all.filter { $0.includedIn == nil && ($0.size ?? 0) > 0 }.sorted {
          ($0.size ?? 0) > ($1.size ?? 0)
        }
        let blocks = sorted.map { r in
          Finding(
            name: r.title, group: m.storageScope == nil ? r.category.capitalized : r.title,
            detail: r.why, gbValue: r.size, modifiedAt: r.modifiedAt)
        }
        if !blocks.isEmpty {
          Strata(
            rows: blocks, ids: Array(blocks.indices),
            selected: sorted.firstIndex { $0.id == m.sourceRowID } ?? 0,
            total: blocks.compactMap(\.gbValue).reduce(0, +)
          ) { index in m.detail = sorted[index] }
        }
      }
      if all.isEmpty { ContentUnavailableView("No matching items", systemImage: "magnifyingglass") }
      ForEach(all) { r in ItemView(m: m, row: r) }
    }
  }
}
struct Evidence: View {
  @ObservedObject var m: Store
  let row: Row
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Image(systemName: row.glyph).font(.title2).foregroundStyle(.tint)
        Text(row.title).font(.title2.bold()).lineLimit(2)
        Spacer()
        Text(row.ref).font(.body.monospaced()).foregroundStyle(.secondary)
      }
      Text("Run \(String(m.data.run))  ·  \(dateText(m.data.run))  ·  \(row.owner)").font(
        .callout.monospaced()
      )
      .foregroundStyle(.secondary)
      Divider()
      ScrollView {
        VStack(alignment: .leading, spacing: 16) {
          HStack {
            measure(row.runtime ? "Memory or status" : "Occupied", gb(row.size))
            Spacer()
            if let value = m.allocation[row.id] {
              measure("Private files", gb(value, digits: 2))
            } else if !row.runtime {
              measure("Possible recovery", row.bound.map { "Up to " + gb($0) } ?? "Unknown")
            }
            Spacer()
            measure(
              "Review",
              row.locked
                ? (row.runtime && !row.held ? "View only" : "Protected")
                : row.rank != nil ? "Recommended" : "Manual")
          }
          if !row.detail.isEmpty { Text(row.detail) }
          block("Why it’s here", row.reason)
          block("Cost of removal", row.cost)
          block("Returned since cleanup", row.returned)
          block("How to prevent it", row.prevent)
          if !row.paths.isEmpty {
            Text("Locations (\(row.paths.count))").font(.headline)
            ForEach(Array(row.paths.enumerated()), id: \.offset) { _, path in
              Text(path).font(.callout.monospaced()).foregroundStyle(.secondary).fixedSize(
                horizontal: false, vertical: true)
              if path.hasPrefix(home.path + "/"), URL(fileURLWithPath: path).hasDirectoryPath {
                Button("Explore in Storage atlas") { m.explore(path) }.buttonStyle(.link)
              }
              Divider()
            }
          }
        }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(
          .trailing, 10)
      }
      Divider()
      HStack {
        Button("Close") { m.detail = nil }.keyboardShortcut(.cancelAction)
        Spacer()
        if !row.locked {
          Button(m.chosen.contains(row.id) ? "Remove from plan" : "Add to plan") {
            m.toggle(row)
            m.detail = nil
          }.buttonStyle(.borderedProminent).disabled(m.working || !m.problem.isEmpty)
        }
      }
    }.padding(25).frame(width: 610, height: 525).modifier(DialogChrome(tint: purple))
  }
  func measure(_ label: String, _ val: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(.callout).foregroundStyle(.secondary)
      Text(val).font(
        label == "Review"
          ? .title3.weight(.semibold) : .system(size: 15, weight: .semibold, design: .monospaced))
    }
  }
  @ViewBuilder func block(_ title: String, _ value: String) -> some View {
    if !value.isEmpty {
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.headline)
        Text(value).foregroundStyle(.secondary)
      }
    }
  }
}
struct Plan: View {
  @ObservedObject var m: Store
  @Local var copied = ""
  @Local var stale = false
  @Local var busy = false
  @Local var pending: Ticket?
  @Local var failure = ""
  var eligible: Bool { m.selected.count == 1 && Cleanup.supports(m.selected[0]) }
  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      DialogHeader(
        symbol: "checklist", title: "Review plan",
        subtitle:
          "\(m.selected.count) selected  ·  \(dateText(m.data.run))  ·  Run \(String(m.data.run))")
      Text(
        eligible
          ? "Check for changes and active use first. You’ll confirm the exact folder before it moves."
          : "Review only. For cleanup, select one supported package cache at a time. You can copy this plan for your agent."
      )
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(m.selected) { r in
            Divider()
            HStack {
              Text(r.ref).font(.body.monospaced()).foregroundStyle(.secondary)
              Text(r.title).fontWeight(.semibold)
              Spacer()
              Text(
                m.allocation[r.id].map { gb($0, digits: 2) + " private" } ?? r.bound.map {
                  "Up to " + gb($0)
                } ?? "Recovery unknown"
              ).font(.callout.monospaced())
            }
            Text(r.cost).foregroundStyle(.secondary)
            ForEach(Array(r.paths.enumerated()), id: \.offset) { _, path in
              Text(path).font(.caption.monospaced()).textSelection(.enabled)
            }
          }
          Divider()
          DisclosureGroup("Agent request") {
            Text(m.prompt).foregroundStyle(.secondary).textSelection(.enabled).padding(.top, 6)
          }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, 10)
      }
      if stale {
        Notice(title: "The scan changed", message: "Reload to review the current items.") {
          Button("Reload") {
            m.plan = false
            m.load()
          }
        }
      } else if !failure.isEmpty {
        Notice(title: "Cleanup needs attention", message: failure) { EmptyView() }
      }
      HStack {
        Button("Close") { m.plan = false }.keyboardShortcut(.cancelAction)
        Spacer()
        if !copied.isEmpty { Label(copied, systemImage: "checkmark").foregroundStyle(.secondary) }
        Button("Copy CLI") { copy(true) }
          .disabled(stale || m.selected.isEmpty)
          .help("Copy a local read-only command bound to this scan and selection")
        Button("Copy request") { copy(false) }
          .disabled(stale || m.selected.isEmpty)
        if eligible {
          Button(busy ? "Checking…" : "Check & move…") { move() }
            .buttonStyle(.borderedProminent).disabled(stale)
        }
      }.disabled(busy)
    }.padding(24).frame(width: 690, height: 470).modifier(DialogChrome(tint: purple))
      .interactiveDismissDisabled(busy)
      .sheet(item: $pending) { ticket in
        TrashDialog(ticket: ticket) { approved in
          pending = nil
          if approved { apply(ticket) }
        }
      }
  }
  func move() {
    guard eligible, !busy else { return }
    let row = m.selected[0]
    let run = m.data.run
    busy = true
    failure = ""
    copied = ""
    Task {
      defer { busy = false }
      do {
        let ticket = try await Task.detached {
          try Cleanup.prepare(run: run, ref: row.ref)
        }.value
        guard m.plan, m.data.run == run, m.selected.map(\.id) == [row.id],
          row.paths == [ticket.path], ticket.key == row.key, ticket.cost == row.cost,
          Double(ticket.kib) * 1024 / 1e9 == row.size
        else {
          stale = true
          return
        }
        pending = ticket
      } catch {
        failure = error.localizedDescription
      }
    }
  }
  func apply(_ ticket: Ticket) {
    guard m.plan, !busy, eligible, m.data.run == ticket.run,
      m.selected.first?.ref == ticket.ref
    else {
      stale = true
      return
    }
    busy = true
    Task {
      defer { busy = false }
      do {
        _ = try await Task.detached { try Cleanup.apply(ticket) }.value
        m.chosen = []
        m.plan = false
        m.load()
        m.go(.receipts)
      } catch {
        failure = error.localizedDescription
      }
    }
  }
  func copy(_ command: Bool) {
    guard let fresh = try? Snapshot.read(), fresh.run == m.data.run,
      m.selected.allSatisfy({ r in
        fresh.rows.contains {
          $0.id == r.id && $0.paths == r.paths && $0.ref == r.ref && !$0.locked
        }
      })
    else {
      stale = true
      copied = ""
      return
    }
    NSPasteboard.general.clearContents()
    let ok = NSPasteboard.general.setString(command ? m.planCommand : m.prompt, forType: .string)
    copied = ok ? (command ? "Command copied" : "Request copied") : ""
  }
}
