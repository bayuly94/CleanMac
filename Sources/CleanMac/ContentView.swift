import SwiftUI

enum SidebarItem: Hashable {
    case all
    case category(CleanCategory)
}

struct ContentView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var login: LoginManager

    @State private var sidebarSelection: SidebarItem? = .all

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $sidebarSelection)
                .navigationSplitViewColumnWidth(min: 205, ideal: 232, max: 285)
        } detail: {
            VStack(spacing: 0) {
                if let report = state.lastReport {
                    ReportBanner(report: report)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                        .padding(.bottom, 2)
                }

                FinderTableHeader()
                Divider()
                FinderTableBody()
                Divider()
                FinderStatusBar()
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .navigationTitle(title)
        }
        .searchable(text: $state.search, placement: .toolbar, prompt: "Cari")
        .toolbar { toolbarContent }
        .onChange(of: sidebarSelection) { _, value in
            switch value {
            case .category(let category):
                state.activeCategory = category
            default:
                state.activeCategory = nil
            }
        }
        .task { state.startIfNeeded() }
        .sheet(isPresented: $state.showConfirm) {
            ConfirmSheet()
                .environmentObject(state)
                .environmentObject(settings)
        }
        .overlay {
            if state.cleaning {
                CleaningOverlay()
            }
        }
        .alert("Terjadi kesalahan", isPresented: errorBinding) {
            Button("OK") { login.lastError = nil }
        } message: {
            Text(login.lastError ?? "")
        }
    }

    private var title: String {
        state.activeCategory?.title ?? "Semua Rekomendasi"
    }

    private var cleanHelp: String {
        state.selected.isEmpty
            ? "Pilih item yang ingin dibersihkan"
            : "Bersihkan \(state.selectedItems.count) item • \(ByteCount.format(state.selectedSize))"
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            HStack(spacing: 16) {
                Menu {
                    Button("Pilih semua yang aman") { state.selectAllSafe(in: state.activeCategory) }
                    Button("Pilih semua yang terlihat") { state.toggleSelectAllVisible() }
                    Divider()
                    Button("Batalkan semua") { state.clearSelection() }
                } label: {
                    Image(systemName: "checklist")
                        .font(.system(size: 13, weight: .medium))
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Pilih item")
                .accessibilityLabel("Pilih item")

                Button { state.rescan() } label: {
                    ZStack {
                        if state.scanning {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13, weight: .medium))
                        }
                    }
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(state.scanning)
                .help(state.scanning ? state.status : "Pindai ulang (⌘R)")
                .accessibilityLabel("Pindai ulang")

                if state.scanning {
                    Button { state.cancelScan() } label: {
                        Image(systemName: "xmark.circle")
                            .font(.system(size: 13, weight: .medium))
                            .frame(width: 24, height: 24)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Hentikan pemindaian")
                    .accessibilityLabel("Hentikan pemindaian")
                }

                Divider()
                    .frame(height: 16)
                    .padding(.horizontal, 2)

                Button { state.showConfirm = true } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "trash")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Bersihkan")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .fixedSize()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .help(cleanHelp)
                .accessibilityLabel("Bersihkan item terpilih")
                .disabled(state.selected.isEmpty || state.scanning || state.cleaning)
            }
            .padding(.trailing, 12)
        }
    }

    private var errorBinding: Binding<Bool> {
        Binding(
            get: { login.lastError != nil },
            set: { if !$0 { login.lastError = nil } }
        )
    }
}

// MARK: - Status bar (Finder style)

struct FinderStatusBar: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack {
            Spacer()
            HStack(spacing: 6) {
                if state.scanning {
                    ProgressView().controlSize(.mini)
                }
                Text(text)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .frame(height: 26)
        .background(.bar)
    }

    private var text: String {
        if state.scanning {
            return "Memindai… \(Int(state.progress * 100))% • \(state.status)"
        }
        if state.selected.isEmpty {
            let visible = state.visibleItems
            let visibleSize = visible.reduce(0) { $0 + $1.size }
            var text = "\(visible.count) item • \(ByteCount.format(visibleSize)) dapat dibebaskan"
            if let scannedAt = state.scannedAt,
               let relative = DateText.relative(scannedAt) {
                text += " • dipindai \(relative)"
            }
            return text
        }
        return "\(state.selectedItems.count) dari \(state.items.count) dipilih • \(ByteCount.format(state.selectedSize))"
    }
}
