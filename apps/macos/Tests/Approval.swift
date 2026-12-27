import AppKit

// Opt-in integration check in a graphical session. No scanner or disk action.
@main struct ApprovalCheck {
  @MainActor static func main() {
    NSApplication.shared.setActivationPolicy(.accessory)
    let ticket = Ticket(
      run: 1, ref: "E1", key: "path:npm", path: "/Demo/.npm/_cacache",
      cost: "Test only. No files will move.", kib: 1024, device: 1, inode: 1)
    for code: UInt16 in [53, 36, 76] {
      let press = Timer(timeInterval: 0.4, repeats: false) { _ in
        MainActor.assumeIsolated {
          guard let panel = NSApp.modalWindow else { fatalError("Missing approval panel") }
          let chars = code == 53 ? "\u{1b}" : code == 76 ? "\u{03}" : "\r"
          let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
            context: nil, characters: chars, charactersIgnoringModifiers: chars,
            isARepeat: false, keyCode: code)!
          NSApp.postEvent(event, atStart: true)
        }
      }
      let timeout = Timer(timeInterval: 4, repeats: false) { _ in
        fatalError("Approval panel failed to cancel")
      }
      RunLoop.main.add(press, forMode: .modalPanel)
      RunLoop.main.add(timeout, forMode: .modalPanel)
      precondition(!ticket.confirm(), "Keyboard event approved cleanup")
      timeout.invalidate()
    }
    print("PASS CLI approval cancels on Escape, Return and keypad Enter")
  }
}
