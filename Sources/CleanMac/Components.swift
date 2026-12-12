import SwiftUI
import AppKit

// MARK: - Sidebar

struct SidebarView: View {
    @EnvironmentObject private var state: AppState
    @Binding var selection: SidebarItem?

    var body: some View {
        List(selection: $selection) {
            Section("Rekomendasi") {
                sidebarRow(.all, title: "Semua Rekomendasi", symbol: "sparkles", tint: .accentColor)
            }

            Section("Kategori") {
                ForEach(CleanCategory.allCases) { category in
                    sidebarRow(
                        .category(category),
                        title: category.title,
                        symbol: category.symbol,
                        tint: category.tint
                    )
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            SidebarStorageFooter()
        }
    }

    private func sidebarRow(_ item: SidebarItem, title: String, symbol: String, tint: Color) -> some View {
        let count: Int = {
            switch item {
            case .all: return state.items.count
            case .category(let category): return state.itemCount(in: category)
            }
        }()

        return HStack(spacing: 7) {
            Label {
                Text(title).lineLimit(1)
            } icon: {
                Image(systemName: symbol).foregroundStyle(tint)
            }

            Spacer(minLength: 4)

            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .tag(item)
    }
}

struct SidebarStorageFooter: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()

            HStack(spacing: 7) {
                Image(systemName: "internaldrive")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 0) {
                    Text("Macintosh HD")
                        .font(.system(size: 11, weight: .medium))
                    Text("\(state.disk.freeText) tersedia dari \(state.disk.totalText)")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }

            ProgressView(value: state.disk.usedFraction)
                .controlSize(.small)
                .tint(state.disk.usedFraction > 0.9 ? .red : .accentColor)

            SettingsLink {
                Label("Pengaturan…", systemImage: "gearshape")
                    .font(.system(size: 10))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}

// MARK: - Table header

private enum SortColumn {
    case name
    case modified
    case size
}

struct FinderTableHeader: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        HStack(spacing: 0) {
            Button { state.toggleSelectAllVisible() } label: {
                Image(systemName: allSelected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 13))
                    .foregroundStyle(allSelected ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .frame(width: 30)
            .help(allSelected ? "Batalkan semua" : "Pilih semua")

            headerLabel("Nama", column: .name)
                .frame(maxWidth: .infinity, alignment: .leading)

            headerLabel("Tanggal Diubah", column: .modified)
                .frame(width: 128, alignment: .leading)

            headerLabel("Ukuran", column: .size)
                .frame(width: 86, alignment: .trailing)
                .padding(.trailing, 8)

            Text("Status")
                .frame(width: 78, alignment: .leading)

            Text("Jenis")
                .frame(width: 118, alignment: .leading)

            Color.clear.frame(width: 22)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .frame(height: 26)
        .background(.bar)
    }

    private func headerLabel(_ title: String, column: SortColumn) -> some View {
        Button { toggleSort(column) } label: {
            HStack(spacing: 3) {
                Text(title)
                if isActive(column) {
                    Image(systemName: settings.sortMode.isDescending ? "chevron.down" : "chevron.up")
                        .font(.system(size: 7, weight: .bold))
                }
            }
            .foregroundStyle(isActive(column) ? Color.primary : Color.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var allSelected: Bool {
        let visible = state.visibleItems
        return !visible.isEmpty && visible.allSatisfy { state.selected.contains($0.id) }
    }

    private func isActive(_ column: SortColumn) -> Bool {
        switch column {
        case .name:
            return settings.sortMode == .nameAsc || settings.sortMode == .nameDesc
        case .modified:
            return settings.sortMode == .modifiedDesc || settings.sortMode == .modifiedAsc
        case .size:
            return settings.sortMode == .sizeDesc || settings.sortMode == .sizeAsc
        }
    }

    private func toggleSort(_ column: SortColumn) {
        switch column {
        case .name:
            settings.sortMode = settings.sortMode == .nameAsc ? .nameDesc : .nameAsc
        case .modified:
            settings.sortMode = settings.sortMode == .modifiedDesc ? .modifiedAsc : .modifiedDesc
        case .size:
            settings.sortMode = settings.sortMode == .sizeDesc ? .sizeAsc : .sizeDesc
        }
        // AppState caches the sorted list, so it has to invalidate explicitly.
        state.refreshSortOrder()
    }
}

// MARK: - Table body

struct FinderTableBody: View {
    @EnvironmentObject private var state: AppState

    @FocusState private var tableFocused: Bool

    var body: some View {
        if state.sortedItems.isEmpty {
            EmptyStateView()
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(state.sortedItems) { item in
                            FinderRow(item: item)
                                .id(item.id)
                            Divider().padding(.leading, 14)
                        }
                    }
                    .padding(.bottom, 8)
                }
                .background(Color(nsColor: .controlBackgroundColor))
                .focusable()
                .focusEffectDisabled()
                .focused($tableFocused)
                .simultaneousGesture(TapGesture().onEnded { tableFocused = true })
                .onKeyPress(.space) {
                    guard tableFocused else { return .ignored }
                    state.toggleFocused()
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    guard tableFocused else { return .ignored }
                    state.focusNext(1)
                    return .handled
                }
                .onKeyPress(.upArrow) {
                    guard tableFocused else { return .ignored }
                    state.focusNext(-1)
                    return .handled
                }
                .onChange(of: state.focusedID) { _, id in
                    guard let id else { return }
                    withAnimation(.easeInOut(duration: 0.12)) {
                        proxy.scrollTo(id, anchor: .center)
                    }
                }
                .onAppear { tableFocused = true }
            }
        }
    }
}

struct FinderRow: View {
    @EnvironmentObject private var state: AppState
    let item: CleanItem

    @State private var hovering = false

    private var isSelected: Bool { state.selected.contains(item.id) }

    var body: some View {
        HStack(spacing: 0) {
            Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                .font(.system(size: 13))
                .foregroundStyle(isSelected ? Color.white : Color.secondary)
                .frame(width: 30)

            HStack(spacing: 7) {
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : item.category.tint)
                    .frame(width: 18)

                Text(item.name)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSelected ? Color.white : Color.primary)
                    .lineLimit(1)

                Text(item.note)
                    .font(.system(size: 10))
                    .foregroundStyle(isSelected ? Color.white.opacity(0.75) : Color.secondary)
                    .lineLimit(1)

                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(DateText.short(item.modified) ?? "—")
                .frame(width: 128, alignment: .leading)
                .lineLimit(1)

            Text(item.size > 0 ? ByteCount.format(item.size) : "—")
                .font(.system(size: 11.5, design: .monospaced))
                .frame(width: 86, alignment: .trailing)
                .padding(.trailing, 8)

            HStack(spacing: 4) {
                Circle()
                    .fill(item.safety.color)
                    .frame(width: 5, height: 5)
                Text(item.safety.label).lineLimit(1)
            }
            .frame(width: 78, alignment: .leading)

            Text(item.category.title)
                .frame(width: 118, alignment: .leading)
                .lineLimit(1)

            Button { state.reveal(item) } label: {
                Image(systemName: "folder")
                    .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .opacity(hovering ? 1 : 0)
            .frame(width: 22)
            .help("Tampilkan di Finder")
        }
        .font(.system(size: 11))
        .foregroundStyle(isSelected ? Color.white.opacity(0.82) : Color.secondary)
        .padding(.horizontal, 14)
        .frame(height: 30)
        .background(rowBackground)
        .overlay {
            if state.focusedID == item.id {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(
                        Color.accentColor.opacity(isSelected ? 0.95 : 0.6),
                        lineWidth: 1
                    )
                    .padding(.horizontal, 3)
                    .padding(.vertical, 1)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            state.focusedID = item.id
            state.toggle(item)
        }
        .onHover { hovering = $0 }
        .contextMenu {
            Button(isSelected ? "Hapus dari pilihan" : "Tambahkan ke pilihan") {
                state.toggle(item)
            }
            Button("Tampilkan di Finder") { state.reveal(item) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(item.category.title), \(item.sizeText), \(item.safety.label)")
        .accessibilityValue(isSelected ? "Dipilih" : "Tidak dipilih")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { state.toggle(item) }
        .help(item.path)
    }

    private var rowBackground: Color {
        if isSelected { return Color.accentColor }
        return hovering ? Color.primary.opacity(0.045) : Color.clear
    }
}

// MARK: - Empty state

struct EmptyStateView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(.tertiary)
            Text(title)
                .font(.system(size: 15, weight: .semibold))
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)

            if !state.scanning && state.items.isEmpty {
                Button("Pindai Sekarang") { state.rescan() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private var icon: String {
        if state.scanning { return "sparkles" }
        if state.items.isEmpty { return "wand.and.stars" }
        return "magnifyingglass"
    }

    private var title: String {
        if state.scanning { return "Sedang memindai…" }
        if state.items.isEmpty { return "Mac kamu terlihat bersih" }
        return "Tidak ada hasil"
    }

    private var message: String {
        if state.scanning {
            return "Menghitung cache, artefak proyek, Xcode, dan Docker. Item akan muncul satu per satu."
        }
        if state.items.isEmpty {
            return "Tekan Pindai Ulang untuk mencari cache dan file yang bisa dibebaskan."
        }
        return "Coba ubah kata kunci pencarian atau pilih kategori lain di sidebar."
    }
}
