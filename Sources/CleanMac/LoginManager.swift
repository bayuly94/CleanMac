import Foundation
import SwiftUI

@MainActor
final class LoginManager: ObservableObject {
    static let shared = LoginManager()

    @Published private(set) var enabled = false
    @Published var lastError: String?

    private let label = "com.bayu.cleanmac.loginitem"

    private var agentURL: URL {
        Paths.inHome("Library/LaunchAgents/\(label).plist")
    }

    private var appPath: String { Bundle.main.bundlePath }

    private init() {
        enabled = FileManager.default.fileExists(atPath: agentURL.path)
    }

    func setEnabled(_ on: Bool) {
        lastError = nil
        if on { install() } else { uninstall() }
        enabled = FileManager.default.fileExists(atPath: agentURL.path)
    }

    /// Rewrites the agent when the .app has moved, so login launch keeps working.
    func refreshIfNeeded() {
        guard enabled else { return }
        do {
            try writeAgent()
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func install() {
        guard appPath.hasSuffix(".app") else {
            lastError = "Auto start butuh app dijalankan dari bundle .app. Jalankan ./build.sh run."
            return
        }
        do {
            try writeAgent()
            bootout()
            let result = Shell.run(
                "/bin/launchctl",
                ["bootstrap", "gui/\(getuid())", agentURL.path],
                timeout: 10
            )
            if !result.succeeded {
                // Plist tetap tersimpan di ~/Library/LaunchAgents dan aktif saat login berikutnya.
                let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                if !message.isEmpty && !message.contains("already bootstrapped") {
                    lastError = "LaunchAgent disimpan, tapi gagal dimuat sekarang: \(message)"
                }
            }
        } catch {
            lastError = "Gagal menyimpan LaunchAgent: \(error.localizedDescription)"
        }
    }

    private func uninstall() {
        bootout()
        try? FileManager.default.removeItem(at: agentURL)
    }

    private func bootout() {
        _ = Shell.run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"], timeout: 10)
    }

    private func writeAgent() throws {
        let directory = agentURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": ["/usr/bin/open", "-a", appPath],
            "RunAtLoad": true,
            "LimitLoadToSessionType": "Aqua",
            "ProcessType": "Interactive"
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: agentURL, options: .atomic)
    }
}
