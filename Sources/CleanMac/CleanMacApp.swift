import SwiftUI

@main
struct CleanMacApp: App {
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
        WindowGroup {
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
            CommandGroup(replacing: .newItem) {}
            CommandMenu("Pindai") {
                Button("Pindai Ulang") { state.rescan() }
                    .keyboardShortcut("r")
                    .disabled(state.scanning)
                Divider()
                Button("Pilih Semua yang Aman") { state.selectAllSafe() }
                Button("Batalkan Pilihan") { state.clearSelection() }
            }
        }

        Settings {
            SettingsView()
                .environmentObject(settings)
                .environmentObject(state)
                .environmentObject(login)
        }
    }
}
