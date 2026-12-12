import SwiftUI
import AppKit

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var login: LoginManager

    @State private var rootWarning: String?

    var body: some View {
        Form {
            Section("Umum") {
                Toggle("Jalankan CleanMac saat login", isOn: Binding(
                    get: { login.enabled },
                    set: { login.setEnabled($0) }
                ))
                Text("Menambahkan LaunchAgent agar app terbuka otomatis setiap kamu masuk ke Mac.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                Toggle("Pindai otomatis saat app dibuka", isOn: $settings.scanOnLaunch)
                Toggle("Pilih item \"Aman\" secara otomatis", isOn: $settings.autoSelectSafe)
                Text("Saat mati (default), semua item mulai tanpa centang agar kamu bisa memeriksa dulu.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Section("Pembersihan") {
                Toggle("Hapus permanen (lewati Trash)", isOn: $settings.permanentDelete)
                if settings.permanentDelete {
                    Label("Item yang dihapus tidak bisa dipulihkan.", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                }
                Text("Default: item dipindahkan ke Trash agar masih bisa dipulihkan.")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            Section("Pemindaian") {
                Toggle("Sertakan Docker", isOn: $settings.includeDocker)
                Toggle("Sertakan file besar & lama", isOn: $settings.includeLargeFiles)
                Stepper("Kedalaman folder proyek: \(settings.scanDepth)",
                        value: $settings.scanDepth, in: 2...8)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Folder proyek")
                        .font(.system(size: 11, weight: .medium))

                    ForEach(settings.projectRoots, id: \.self) { root in
                        HStack(spacing: 6) {
                            Image(systemName: "folder")
                                .foregroundStyle(.secondary)
                            Text(root)
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button { settings.removeRoot(root) } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.red)
                        }
                    }

                    HStack {
                        Button("Tambah Folder…") { addFolder() }
                        Button("Gunakan Default") { settings.resetRoots() }
                    }

                    if let rootWarning {
                        Label(rootWarning, systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(.orange)
                    }

                    Text("Folder di luar home (misalnya di drive eksternal) juga didukung.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }

            if let error = login.lastError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(.red)
                }
            }

            Section {
                HStack {
                    Button("Pindai Ulang Sekarang") { state.rescan() }
                        .disabled(state.scanning)
                    Spacer()
                    Text("Semua pemindaian berjalan lokal di Mac ini.")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 600)
    }

    private func addFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = "Tambahkan"
        panel.message = "Pilih folder yang berisi project kamu (boleh di drive eksternal)"

        if panel.runModal() == .OK {
            rootWarning = nil
            for url in panel.urls {
                if !settings.addRoot(url) {
                    rootWarning = "\(Paths.abbreviate(url)) terlalu luas untuk dijadikan folder proyek."
                }
            }
        }
    }
}
