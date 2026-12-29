import SwiftUI

struct CleanButton: View {
  @ObservedObject var m: Store
  let row: Row
  var body: some View {
    if Cleanup.candidate(row) {
      Button("Clean…") {
        m.detail = nil
        m.cleanTarget = row
      }.buttonStyle(.borderedProminent).tint(Neon.accent)
        .disabled(m.working || m.measuring || !m.problem.isEmpty || m.cleanTarget != nil)
        .help("Check " + row.title + " for active use before moving it to Trash")
        .accessibilityLabel("Clean " + row.title)
    }
  }
}

struct QuickClean: View {
  @ObservedObject var m: Store
  let row: Row
  @Local var ticket: Ticket?
  @Local var failure = ""
  @Local var moving = false
  var body: some View {
    VStack(spacing: 0) {
      if let ticket, !moving {
        TrashDialog(ticket: ticket) { approved in
          guard approved else {
            m.cleanTarget = nil
            return
          }
          guard !moving else { return }
          moving = true
          Task {
            do {
              let receipt = try await Task.detached { try Cleanup.apply(ticket) }.value
              m.cleanTarget = nil
              m.load()
              if receipt.state == "trashed" { m.lastMove = receipt } else { m.go(.receipts) }
            } catch {
              self.ticket = nil
              failure = error.localizedDescription
              moving = false
            }
          }
        }
      } else {
        VStack(alignment: .leading, spacing: 18) {
          Text(row.title).font(.title2.bold())
          if failure.isEmpty {
            ProgressView(
              moving
                ? "Rechecking and moving to Trash…" : "Checking size, ownership and active use…")
          } else {
            Text(failure).fixedSize(horizontal: false, vertical: true)
            Button("Close") { m.cleanTarget = nil }.keyboardShortcut(.cancelAction)
          }
        }.padding(24).frame(width: 476, alignment: .leading).modifier(DialogChrome(tint: jade))
      }
    }.interactiveDismissDisabled(moving).task {
      let run = m.data.run
      do {
        let checked = try await Task.detached { try Cleanup.prepare(run: run, ref: row.ref) }.value
        guard !Task.isCancelled, m.data.run == run, checked.key == row.key,
          [checked.path] == row.paths, checked.cost == row.cost,
          Double(checked.kib) * 1024 / 1e9 == row.size
        else { throw Hold("Scan changed. Scan again.") }
        ticket = checked
      } catch { failure = error.localizedDescription }
    }
  }
}

struct Review: View {
  @Environment(\.accessibilityReduceMotion) private var reduced
  @ObservedObject var m: Store
  var body: some View {
    let rows = m.data.rows.filter(Cleanup.candidate).sorted { ($0.size ?? 0) > ($1.size ?? 0) }
    let left = rows.compactMap(\.size).reduce(0, +)
    let moved = m.receipts.filter { $0.run == m.data.run && $0.state == "trashed" }
      .reduce(0.0) { $0 + Double($1.kib) * 1024 / 1e9 }
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Clean up").font(.largeTitle.bold())
        Spacer()
        Button("Receipts") { m.go(.receipts) }
        Button("Protected items") { m.go(.held) }
      }
      HStack(alignment: .firstTextBaseline) {
        Text(gb(left)).font(.system(size: 30, weight: .semibold)).monospacedDigit()
        Text("in package caches").foregroundStyle(.secondary)
        Spacer()
        Text(gb(moved) + " moved to Trash").foregroundStyle(jade).monospacedDigit()
      }
      if left + moved > 0 { ProgressView(value: moved, total: left + moved).tint(jade) }
      if rows.isEmpty {
        ContentUnavailableView(
          "No eligible caches", systemImage: "checkmark.circle",
          description: Text("Scan again to find new package caches."))
      }
      ForEach(rows) { row in ItemView(m: m, row: row) }
      Text("Each folder is checked before it moves. Trash still uses disk space.").foregroundStyle(
        .secondary)
    }.animation(reduced ? nil : .easeOut(duration: 0.22), value: rows.map(\.id))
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
      if m.page == .review && m.query.isEmpty {
        EmptyView()
      } else if !row.locked {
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
                Text(row.ref).font(.caption.monospacedDigit()).foregroundStyle(.secondary).help(
                  "Agent row ID for scan " + String(m.data.run))
              }
            }
            if let time = row.modifiedAt, let age = elapsed(time) {
              Text("Modified " + age).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                .help(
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
              .system(size: 13, weight: .medium)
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
      CleanButton(m: m, row: row)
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
        Text(row.ref).font(.body.monospacedDigit()).foregroundStyle(.secondary)
      }
      Text("Run \(String(m.data.run))  ·  \(dateText(m.data.run))  ·  \(row.owner)").font(
        .callout.monospacedDigit()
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
              "Status",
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
              Text(path).font(.callout.monospacedDigit()).foregroundStyle(.secondary).fixedSize(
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
        if Cleanup.candidate(row) {
          Button("Clean…") {
            m.pendingClean = row
            m.detail = nil
          }
          .buttonStyle(.borderedProminent).disabled(m.working || m.measuring || !m.problem.isEmpty)
        } else {
          Text(row.locked ? "Protected" : "Inspect only").foregroundStyle(.secondary)
        }
      }
    }.padding(25).frame(width: 610, height: 525).modifier(DialogChrome(tint: purple))
  }
  func measure(_ label: String, _ val: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label).font(.callout).foregroundStyle(.secondary)
      Text(val).font(
        label == "Status"
          ? .title3.weight(.semibold) : .system(size: 15, weight: .semibold))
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
        symbol: "checklist", title: "Selection",
        subtitle:
          "\(m.selected.count) selected  ·  \(dateText(m.data.run))  ·  Run \(String(m.data.run))")
      Text(
        eligible
          ? "Check for changes and active use first. You’ll confirm the exact folder before it moves."
          : "For cleanup, select one supported package cache at a time. You can copy this plan for your agent."
      )
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          ForEach(m.selected) { r in
            Divider()
            HStack {
              Text(r.ref).font(.body.monospacedDigit()).foregroundStyle(.secondary)
              Text(r.title).fontWeight(.semibold)
              Spacer()
              Text(
                m.allocation[r.id].map { gb($0, digits: 2) + " private" } ?? r.bound.map {
                  "Up to " + gb($0)
                } ?? "Recovery unknown"
              ).font(.callout.monospacedDigit())
            }
            Text(r.cost).foregroundStyle(.secondary)
            ForEach(Array(r.paths.enumerated()), id: \.offset) { _, path in
              Text(path).font(.caption.monospacedDigit()).textSelection(.enabled)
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
