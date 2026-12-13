import SwiftUI
import AppKit

@main
struct CleanMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @StateObject private var settings: AppSettings
    @StateObject private var state: AppState
    @StateObject private var login: LoginManager

    init() {
        // Hidden maintenance flag: `--login-item=on|off` toggles the LaunchAgent without UI.
        if let argument = CommandLine.arguments.first(where: { $0.hasPrefix("--login-item=") }) {
            let value = argument.split(separator: "=").last.map(String.init) ?? ""
            let login = LoginManager.shared
            login.setEnabled(value == "on")
            if let error = login.lastError {
                FileHandle.standardError.write(Data("\(error)\n".utf8))
                exit(1)
            }
            print(login.enabled ? "login-item: on" : "login-item: off")
            exit(0)
        }

        let settings = AppSettings()
        _settings = StateObject(wrappedValue: settings)
        _state = StateObject(wrappedValue: AppState(settings: settings))
        _login = StateObject(wrappedValue: LoginManager.shared)
        LoginManager.shared.refreshIfNeeded()
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            ContentView()
                .environmentObject(state)
                .environmentObject(settings)
                .environmentObject(login)
                .frame(minWidth: 1020, minHeight: 620)
                .preferredColorScheme(DemoMode.forceLightAppearance ? .light : nil)
        }
        .defaultSize(width: 1200, height: 720)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Buka Jendela") { openWindow(id: "main") }
                    .keyboardShortcut("n")
            }
            CommandMenu("Pindai") {
                Button("Pindai Ulang") { state.rescan() }
                    .keyboardShortcut("r")
                    .disabled(state.scanning)
                Button("Hentikan Pemindaian") { state.cancelScan() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!state.scanning)
                Divider()
                Button("Pilih Semua yang Aman") { state.selectAllSafe() }
                Button("Batalkan Pilihan") { state.clearSelection() }
            }
            CommandMenu("Pilih") {
                Button("Pilih Semua") { selectAll() }
                    .keyboardShortcut("a", modifiers: .command)
                Divider()
                Button("Item Berikutnya") { state.focusNext(1) }
                    .keyboardShortcut(.downArrow, modifiers: .command)
                Button("Item Sebelumnya") { state.focusNext(-1) }
                    .keyboardShortcut(.upArrow, modifiers: .command)
                Button("Pilih/Batalkan Item (Spasi)") { state.toggleFocused() }
                    .disabled(state.focusedID == nil)
            }
        }

        Settings {
            SettingsView()
                .environmentObject(settings)
                .environmentObject(state)
                .environmentObject(login)
        }
    }

    /// Cmd+A should select all rows, but must keep working inside the search field.
    @MainActor
    private func selectAll() {
        if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
            NSApp.sendAction(#selector(NSText.selectAll(_:)), to: responder, from: nil)
        } else {
            state.selectAllVisible()
        }
    }
}
