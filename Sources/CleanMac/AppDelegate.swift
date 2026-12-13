import AppKit

/// Asks before quitting and then terminates for real: no background process and
/// no menu bar icon. Closing the last window triggers the same confirmation.
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Set once the user has confirmed, so no second prompt appears while the
    /// app is finishing its termination.
    private var approved = false

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if approved || shouldSkipConfirmation {
            return .terminateNow
        }

        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = "Keluar dari CleanMac?"
        alert.informativeText = "Aplikasi akan ditutup sepenuhnya. Tidak ada proses yang berjalan di background dan tidak ada ikon di menu bar."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Keluar")
        alert.addButton(withTitle: "Batal")
        alert.buttons.first?.keyEquivalent = "\r"
        alert.buttons.last?.keyEquivalent = "\u{1b}"

        guard alert.runModal() == .alertFirstButtonReturn else {
            return .terminateCancel
        }

        approved = true
        return .terminateNow
    }

    /// Brings the window back when the Dock icon is clicked after cancelling.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            sender.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
        }
        return true
    }

    /// Programmatic exits (smoke tests, hidden maintenance flags) must not block
    /// on a modal alert.
    private var shouldSkipConfirmation: Bool {
        ProcessInfo.processInfo.arguments.contains { argument in
            argument == "--dump-scan" || argument.hasPrefix("--login-item=")
        }
    }
}
