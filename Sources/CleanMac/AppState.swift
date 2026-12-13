import SwiftUI
import AppKit

@MainActor
final class AppState: ObservableObject {
    let settings: AppSettings

    @Published var items: [CleanItem] = [] {
        didSet { derivedRevision &+= 1 }
    }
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
    @Published var scannedAt: Date?
    @Published var usingCachedResults = false
    @Published var focusedID: String?

    private var scanTask: Task<Void, Never>?
    private var scanController: ScanController?
    private var scanID = UUID()
    private var didStart = false
    private var terminationObserver: NSObjectProtocol?

    // Derived list cache: recomputing filters and sorts on every SwiftUI render
    // showed up in profiles once the list grew past a few dozen rows.
    private var derivedRevision = 0
    private var cachedKey = ""
    private var cachedVisible: [CleanItem] = []
    private var cachedSorted: [CleanItem] = []

    init(settings: AppSettings) {
        self.settings = settings
        // Quitting mid-scan must not leave du/find running as orphan processes.
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.cancelScan()
            }
        }
    }

    // MARK: - Derived data

    var visibleItems: [CleanItem] {
        rebuildDerivedIfNeeded()
        return cachedVisible
    }

    /// Flat, Finder-style list ordered by the active column sort.
    var sortedItems: [CleanItem] {
        rebuildDerivedIfNeeded()
        return cachedSorted
    }

    private func rebuildDerivedIfNeeded() {
        let query = search.trimmingCharacters(in: .whitespaces).lowercased()
        let key = "\(derivedRevision)|\(activeCategory?.rawValue ?? "-")|\(settings.sortMode.rawValue)|\(query)"
        guard key != cachedKey else { return }

        var list = items
        if let activeCategory {
            list = list.filter { $0.category == activeCategory }
        }
        if !query.isEmpty {
            list = list.filter {
                $0.name.lowercased().contains(query) ||
                $0.path.lowercased().contains(query) ||
                $0.note.lowercased().contains(query)
            }
        }

        cachedVisible = list
        cachedSorted = settings.sortMode.sorted(list)
        cachedKey = key
    }

    /// Called when the sort mode changes outside `items` (the column headers).
    func refreshSortOrder() {
        derivedRevision &+= 1
        objectWillChange.send()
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

    // MARK: - Scanning

    func startIfNeeded() {
        guard !didStart else { return }
        didStart = true

        if DemoMode.isEnabled {
            loadDemo()
            return
        }

        let restored = restoreSnapshot()
        let forcedDump = ProcessInfo.processInfo.arguments.contains("--dump-scan")
        if settings.scanOnLaunch || forcedDump {
            // Keep the restored list on screen while the fresh scan runs.
            beginScan(clearExisting: !restored)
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
        scannedAt = Date()
        usingCachedResults = false
        focusedID = nil
        status = "\(items.count) rekomendasi ditemukan"
    }

    @discardableResult
    private func restoreSnapshot() -> Bool {
        guard let snapshot = SnapshotStore.load() else { return false }

        items = snapshot.items
        selected = []
        disk = snapshot.disk
        scannedAt = snapshot.scannedAt
        usingCachedResults = true
        progress = 1
        status = "Menampilkan hasil pemindaian terakhir"

        if settings.autoSelectSafe {
            for item in items where item.safety == .safe {
                selected.insert(item.id)
            }
        }
        return true
    }

    func rescan() {
        if DemoMode.isEnabled {
            loadDemo()
            return
        }
        beginScan(clearExisting: true)
    }

    func cancelScan() {
        guard scanning else { return }

        // Invalidating the ID makes any late update from the old stream a no-op.
        scanID = UUID()
        scanController?.cancel()
        scanController = nil
        scanTask?.cancel()
        scanTask = nil
        scanning = false

        if items.isEmpty {
            status = "Pemindaian dihentikan"
        } else {
            status = "Pemindaian dihentikan • hasil sebelumnya tetap ditampilkan"
        }
    }

    private func beginScan(clearExisting: Bool) {
        scanController?.cancel()
        scanTask?.cancel()

        let id = UUID()
        scanID = id
        let controller = ScanController()
        scanController = controller

        if clearExisting {
            items = []
            selected = []
            focusedID = nil
            lastReport = nil
            scannedAt = nil
            usingCachedResults = false
            progress = 0
        }

        scanning = true
        status = clearExisting ? "Memulai pemindaian…" : "Memperbarui daftar di latar belakang…"

        let scanner = Scanner(
            roots: settings.rootURLs,
            includeDocker: settings.includeDocker,
            includeLargeFiles: settings.includeLargeFiles,
            depth: settings.scanDepth
        )
        let stream = scanner.scan(controller: controller)

        scanTask = Task { [weak self] in
            guard let self else { return }
            var collected: [CleanItem] = []
            var seen = Set<String>()
            var finishedNormally = false

            for await update in stream {
                guard self.scanID == id, !Task.isCancelled else { break }
                if update.finished { finishedNormally = true }

                if let newStatus = update.status { self.status = newStatus }
                if let fraction = update.fraction { self.progress = fraction }

                if !update.items.isEmpty {
                    var fresh: [CleanItem] = []
                    for item in update.items where seen.insert(item.id).inserted {
                        fresh.append(item)
                        collected.append(item)
                    }

                    if clearExisting && !fresh.isEmpty {
                        self.items.append(contentsOf: fresh)
                        if self.settings.autoSelectSafe {
                            for item in fresh where item.safety == .safe {
                                self.selected.insert(item.id)
                            }
                        }
                    }
                }
            }

            guard self.scanID == id else { return }
            self.scanning = false
            self.scanController = nil

            // The stream's onTermination cancels the controller even after a normal
            // finish, so only the explicit finished flag can tell the two apart.
            let cancelled = !finishedNormally && (Task.isCancelled || controller.isCancelled)
            if cancelled {
                if self.items.isEmpty {
                    self.status = "Pemindaian dihentikan"
                } else {
                    self.status = "Pemindaian dihentikan • hasil sebelumnya tetap ditampilkan"
                }
                return
            }

            if clearExisting {
                self.items = collected
            } else {
                let previousSelection = self.selected
                self.items = collected
                self.selected = previousSelection.intersection(Set(collected.map(\.id)))
                if self.settings.autoSelectSafe {
                    for item in collected where item.safety == .safe {
                        self.selected.insert(item.id)
                    }
                }
                if let focused = self.focusedID,
                   !collected.contains(where: { $0.id == focused }) {
                    self.focusedID = nil
                }
            }

            self.progress = 1
            self.scannedAt = Date()
            self.usingCachedResults = false
            self.disk = .load()
            self.persistSnapshot()
            self.dumpScanIfRequested()

            if self.items.isEmpty {
                self.status = "Tidak ada yang perlu dibersihkan"
            } else {
                self.status = "\(self.items.count) rekomendasi ditemukan"
            }
        }
    }

    private func persistSnapshot() {
        guard !DemoMode.isEnabled else { return }
        guard !items.isEmpty else {
            SnapshotStore.clear()
            return
        }
        SnapshotStore.save(ScanSnapshot(
            scannedAt: scannedAt ?? Date(),
            items: items,
            disk: disk
        ))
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

    // MARK: - Keyboard focus

    func focusNext(_ offset: Int) {
        let list = sortedItems
        guard !list.isEmpty else { return }

        if let id = focusedID,
           let index = list.firstIndex(where: { $0.id == id }) {
            let next = min(max(index + offset, 0), list.count - 1)
            focusedID = list[next].id
        } else {
            focusedID = offset < 0 ? list.last?.id : list.first?.id
        }
    }

    func toggleFocused() {
        guard let id = focusedID,
              let item = items.first(where: { $0.id == id }) else { return }
        toggle(item)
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

        // Never let a background refresh replace the list mid-cleanup.
        if scanning { cancelScan() }

        showConfirm = false
        cleaning = true
        cleanStatus = "Menyiapkan…"
        let permanent = settings.permanentDelete
        let roots = settings.rootURLs

        Task {
            let report = await Cleaner.clean(
                items: chosen,
                permanent: permanent,
                allowedRoots: roots
            ) { message in
                self.cleanStatus = message
            }

            lastReport = report
            items.removeAll { report.removedIDs.contains($0.id) }
            selected.subtract(report.removedIDs)
            cleaning = false
            disk = .load()
            persistSnapshot()
            status = Self.cleanSummary(report)
        }
    }

    /// Empties Trash after a run that only moved items there.
    func emptyTrashNow() {
        guard !cleaning, !DemoMode.isEnabled else { return }

        if scanning { cancelScan() }

        let existing = items.first { $0.category == .trash }
        let item = CleanItem(
            id: existing?.id ?? "empty-trash",
            name: "Trash",
            path: "~/.Trash",
            note: "Dikosongkan permanen",
            category: .trash,
            safety: .caution,
            size: existing?.size ?? 0,
            modified: nil,
            symbol: "trash.fill",
            action: .emptyTrash
        )

        cleaning = true
        cleanStatus = "Mengosongkan Trash…"

        Task {
            let report = await Cleaner.clean(items: [item], permanent: true) { message in
                self.cleanStatus = message
            }

            items.removeAll { $0.category == .trash }
            selected.subtract(report.removedIDs)

            if var merged = lastReport {
                merged.freed += report.freed
                merged.removedIDs.formUnion(report.removedIDs)
                merged.failures.append(contentsOf: report.failures)
                // The trashed items are no longer recoverable, so the banner should
                // stop offering "Kosongkan Trash".
                merged.trashedCount = 0
                merged.trashedSize = 0
                lastReport = merged
            } else {
                lastReport = report
            }

            cleaning = false
            disk = .load()
            persistSnapshot()

            if report.hasFailures {
                status = "Trash belum kosong sepenuhnya"
            } else {
                status = "Trash dikosongkan • \(report.freedText) dibebaskan"
            }
        }
    }

    private static func cleanSummary(_ report: CleanReport) -> String {
        var parts: [String] = []
        if report.trashedCount > 0 {
            parts.append("\(report.trashedCount) item • \(report.trashedText) dipindahkan ke Trash")
        }
        if report.freed > 0 {
            parts.append("\(report.freedText) dibebaskan")
        }
        if parts.isEmpty {
            parts.append("\(report.itemCount) item dibersihkan")
        }

        var text = "Selesai • " + parts.joined(separator: " • ")
        if report.hasFailures {
            text += " • \(report.failures.count) gagal"
        }
        return text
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
