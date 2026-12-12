import SwiftUI
import AppKit

@MainActor
final class AppState: ObservableObject {
    let settings: AppSettings

    @Published var items: [CleanItem] = []
    @Published var selected: Set<String> = []
    @Published var scanning = false
    @Published var status = "Siap memindai"
    @Published var progress: Double = 0
    @Published var activeCategory: CleanCategory?
    @Published var search = ""
    @Published var cleaning = false
    @Published var cleanStatus = ""
    @Published var lastReport: CleanReport?
    @Published var showConfirm = false
    @Published var disk = DiskInfo.load()

    private var scanTask: Task<Void, Never>?
    private var didStart = false

    init(settings: AppSettings) {
        self.settings = settings
    }

    // MARK: - Derived data

    var visibleItems: [CleanItem] {
        var list = items
        if let activeCategory {
            list = list.filter { $0.category == activeCategory }
        }
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        if !query.isEmpty {
            list = list.filter {
                $0.name.lowercased().contains(query) ||
                $0.path.lowercased().contains(query) ||
                $0.note.lowercased().contains(query)
            }
        }
        return list
    }

    /// Flat, Finder-style list ordered by the active column sort.
    var sortedItems: [CleanItem] {
        let list = visibleItems
        switch settings.sortMode {
        case .sizeDesc:
            return list.sorted { $0.size > $1.size }
        case .sizeAsc:
            return list.sorted { $0.size < $1.size }
        case .nameAsc:
            return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        case .nameDesc:
            return list.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedDescending }
        case .modifiedDesc:
            return list.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        case .modifiedAsc:
            return list.sorted { ($0.modified ?? .distantPast) < ($1.modified ?? .distantPast) }
        }
    }

    var selectedItems: [CleanItem] {
        items.filter { selected.contains($0.id) }
    }

    var selectedSize: Int64 {
        selectedItems.reduce(0) { $0 + $1.size }
    }

    var totalSize: Int64 {
        items.reduce(0) { $0 + $1.size }
    }

    var selectedCautionCount: Int {
        selectedItems.filter { $0.safety == .caution }.count
    }

    func itemCount(in category: CleanCategory?) -> Int {
        guard let category else { return items.count }
        return items.filter { $0.category == category }.count
    }

    func size(in category: CleanCategory?) -> Int64 {
        guard let category else { return totalSize }
        return items.filter { $0.category == category }.reduce(0) { $0 + $1.size }
    }

    // MARK: - Scanning

    func startIfNeeded() {
        guard !didStart else { return }
        didStart = true
        if DemoMode.isEnabled {
            loadDemo()
            return
        }
        if settings.scanOnLaunch {
            rescan()
        }
    }

    /// Loads privacy-safe sample data for documentation screenshots.
    private func loadDemo() {
        scanTask?.cancel()
        scanning = false
        cleaning = false
        showConfirm = false
        search = ""
        activeCategory = nil
        lastReport = nil
        items = DemoMode.items()
        selected = DemoMode.selectedIDs
        disk = DemoMode.disk
        progress = 1
        status = "\(items.count) rekomendasi ditemukan"
    }

    func rescan() {
        if DemoMode.isEnabled {
            loadDemo()
            return
        }

        scanTask?.cancel()

        items = []
        selected = []
        lastReport = nil
        scanning = true
        progress = 0
        status = "Memulai pemindaian…"

        let scanner = Scanner(
            roots: settings.rootURLs,
            includeDocker: settings.includeDocker,
            includeLargeFiles: settings.includeLargeFiles,
            depth: settings.scanDepth
        )
        let stream = scanner.scan()

        scanTask = Task { [weak self] in
            guard let self else { return }
            var seen = Set<String>()

            for await update in stream {
                if Task.isCancelled { break }

                if let newStatus = update.status { status = newStatus }
                if let fraction = update.fraction { progress = fraction }

                if !update.items.isEmpty {
                    var fresh: [CleanItem] = []
                    for item in update.items where seen.insert(item.id).inserted {
                        fresh.append(item)
                    }
                    if !fresh.isEmpty {
                        items.append(contentsOf: fresh)
                        if settings.autoSelectSafe {
                            for item in fresh where item.safety == .safe {
                                selected.insert(item.id)
                            }
                        }
                    }
                }

                if update.finished {
                    scanning = false
                    status = "\(items.count) rekomendasi ditemukan"
                    progress = 1
                    disk = .load()
                    dumpScanIfRequested()
                }
            }

            scanning = false
            if items.isEmpty {
                status = "Tidak ada yang perlu dibersihkan"
            }
        }
    }

    // MARK: - Selection

    func toggle(_ item: CleanItem) {
        if selected.contains(item.id) {
            selected.remove(item.id)
        } else {
            selected.insert(item.id)
        }
    }

    func selectAllSafe(in category: CleanCategory? = nil) {
        for item in items where item.safety == .safe {
            if let category, item.category != category { continue }
            selected.insert(item.id)
        }
    }

    func selectAllVisible() {
        for item in visibleItems {
            selected.insert(item.id)
        }
    }

    func toggleSelectAllVisible() {
        let visible = visibleItems
        let allSelected = !visible.isEmpty && visible.allSatisfy { selected.contains($0.id) }
        if allSelected {
            for item in visible { selected.remove(item.id) }
        } else {
            for item in visible { selected.insert(item.id) }
        }
    }

    func clearSelection() {
        selected.removeAll()
    }

    // MARK: - Cleaning

    func cleanSelected() {
        let chosen = selectedItems
        guard !chosen.isEmpty, !cleaning else { return }

        if DemoMode.isEnabled {
            showConfirm = false
            status = "Mode demo • pembersihan dinonaktifkan"
            return
        }

        showConfirm = false
        cleaning = true
        cleanStatus = "Menyiapkan…"
        let permanent = settings.permanentDelete

        Task {
            let report = await Cleaner.clean(items: chosen, permanent: permanent) { message in
                self.cleanStatus = message
            }

            lastReport = report
            items.removeAll { report.removedIDs.contains($0.id) }
            selected.subtract(report.removedIDs)
            cleaning = false
            disk = .load()

            if report.hasFailures {
                status = "Selesai dengan \(report.failures.count) masalah"
            } else {
                status = "Selesai • \(report.freedText) dibebaskan"
            }
        }
    }

    // MARK: - Finder

    func reveal(_ item: CleanItem) {
        guard !DemoMode.isEnabled else { return }
        switch item.action {
        case .trash(let urls), .delete(let urls):
            if let url = urls.first {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        default:
            break
        }
    }

    // MARK: - Debug

    /// `--dump-scan [path]` writes the scan result as JSON and quits. Useful for smoke tests.
    private func dumpScanIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--dump-scan") else { return }

        let index = arguments.firstIndex(of: "--dump-scan") ?? 0
        let path = index + 1 < arguments.count ? arguments[index + 1] : "/tmp/cleanmac-scan.json"

        let payload: [[String: Any]] = sortedItems.map { item in
            [
                "id": item.id,
                "name": item.name,
                "path": item.path,
                "note": item.note,
                "category": item.category.rawValue,
                "safety": item.safety.rawValue,
                "size": item.size
            ]
        }
        let wrapper: [String: Any] = [
            "generatedAt": ISO8601DateFormatter().string(from: Date()),
            "count": items.count,
            "totalSize": totalSize,
            "sortMode": settings.sortMode.rawValue,
            "disk": ["total": disk.total, "free": disk.free],
            "items": payload
        ]
        if let data = try? JSONSerialization.data(withJSONObject: wrapper, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: path))
        }
        NSApp.terminate(nil)
    }
}
