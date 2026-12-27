import SwiftUI
struct Receipts: View {
  @ObservedObject var m: Store
  var body: some View {
    ContentUnavailableView("No cleanup receipts yet", systemImage: "clock.arrow.circlepath",
      description: Text("Completed cleanup actions on this Mac will appear here."))
  }
}
