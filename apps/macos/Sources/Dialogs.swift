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

enum Neon {
  static let base = Color(0x121218)
  static let sidebar = Color(0x1C1C22)
  static let accent = Color(0x8057D6)
  static let highlight = Color(0xBBA4FF)
}

// Shared by the Mac window and the CLI's local approval panel.
struct DialogHeader: View {
  let symbol: String
  let title: String
  let subtitle: String
  var tint = Neon.highlight

  var body: some View {
    HStack(spacing: 15) {
      Image(systemName: symbol)
        .font(.system(size: 23, weight: .medium))
        .foregroundStyle(tint)
        .frame(width: 48, height: 48)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(tint.opacity(0.18)))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 4) {
        Text(title).font(.system(size: 20, weight: .semibold)).accessibilityAddTraits(.isHeader)
        Text(subtitle).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
    }
  }
}

struct DialogChrome: ViewModifier {
  var tint: Color
  func body(content: Content) -> some View {
    content
      .background(alignment: .topTrailing) {
        Canvas { ctx, size in
          // A quiet, broken field of square dots along the upper edge.
          for i in 0..<32 {
            for j in 0..<18 {
              let dx = Double(i) * 5
              let dy = Double(j) * 5
              let distance = hypot(dx * 0.56, dy)
              let intensity = max(0, 1 - distance / 85)
              let pattern: Int = i * 79 + j * (53 + i * 7)
              let threshold = Double(pattern % 101) / 100.0
              guard threshold < intensity else { continue }
              let rect = CGRect(x: size.width - dx - 3, y: dy, width: 2, height: 2)
              ctx.fill(Path(rect), with: .color(tint.opacity(0.32 * intensity)))
            }
          }
        }.frame(width: 164, height: 90).accessibilityHidden(true).allowsHitTesting(false)
      }
      .background(
        LinearGradient(
          colors: [Color(0x202029), Color(0x17171F)], startPoint: .topLeading,
          endPoint: .bottomTrailing)
      )
      .preferredColorScheme(.dark)
      .tint(Neon.accent)
  }
}

struct ScanDialog: View {
  let selectionCount: Int
  let respond: (Bool) -> Void
  var body: some View {
    VStack(spacing: 20) {
      DialogHeader(
        symbol: "internaldrive", title: "Scan this Mac?",
        subtitle: "Check storage and running processes.")
      VStack(spacing: 0) {
        line("clock.arrow.circlepath", "Scan history", "Saved on this Mac")
        Divider().padding(.leading, 26)
        line("minus.circle", "Skipped checks", "Docker and GitHub CLI")
        if selectionCount > 0 {
          Divider().padding(.leading, 26)
          line(
            "checkmark.square", "Reset selection",
            selectionCount == 1 ? "1 selected item" : "\(selectionCount) selected items",
            tint: amber)
        }
      }.padding(.horizontal, 14).padding(.vertical, 2)
        .background(.white.opacity(0.038), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(.white.opacity(0.07)))
      HStack(spacing: 10) {
        Label("No files removed", systemImage: "checkmark.shield")
          .font(.callout).foregroundStyle(jade)
        Spacer()
        Button("Cancel") { respond(false) }.keyboardShortcut(.cancelAction)
        Button("Scan Mac") { respond(true) }.buttonStyle(.borderedProminent)
          .keyboardShortcut(.defaultAction)
      }.controlSize(.large)
    }.padding(24).frame(width: 448).modifier(DialogChrome(tint: purple))
  }
  private func line(_ icon: String, _ title: String, _ value: String, tint: Color = .secondary)
    -> some View
  {
    HStack(spacing: 9) {
      Image(systemName: icon).frame(width: 17).foregroundStyle(tint).accessibilityHidden(true)
      Text(title)
      Spacer()
      Text(value).font(.callout.monospaced()).foregroundStyle(tint)
    }.padding(.vertical, 11)
  }
}

struct Notice<Actions: View>: View {
  let title: String
  let message: String
  @ViewBuilder let actions: () -> Actions
  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      Image(systemName: "exclamationmark.triangle").font(.title3).foregroundStyle(amber)
      VStack(alignment: .leading, spacing: 3) {
        Text(title).font(.headline)
        Text(message).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(
          horizontal: false, vertical: true)
      }
      Spacer(minLength: 0)
      actions()
    }.padding(13)
      .background(amber.opacity(0.065), in: RoundedRectangle(cornerRadius: 12))
      .overlay(RoundedRectangle(cornerRadius: 12).stroke(amber.opacity(0.17)))
  }
}

struct ScanReport: View {
  let text: String
  let run: Int
  let dismiss: () -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      DialogHeader(
        symbol: "text.alignleft", title: "Scan report",
        subtitle: "\(dateText(run))  ·  Run \(String(run))")
      ScrollView([.horizontal, .vertical]) {
        Text(text).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
          .fixedSize().padding(16)
      }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Neon.base, in: RoundedRectangle(cornerRadius: 13))
        .clipShape(RoundedRectangle(cornerRadius: 13))
      HStack {
        Label("Check for private paths and names before sharing.", systemImage: "lock")
          .font(.callout).foregroundStyle(.secondary)
        Spacer()
        Button("Done", action: dismiss).keyboardShortcut(.cancelAction).controlSize(.large)
      }
    }.padding(24).frame(width: 860, height: 570).modifier(DialogChrome(tint: purple))
  }
}
