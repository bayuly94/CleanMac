import Foundation

struct Scanner: Sendable {
    let roots: [URL]
    let includeDocker: Bool
    let includeLargeFiles: Bool
    let depth: Int

    func scan() -> AsyncStream<ScanUpdate> {
        AsyncStream(bufferingPolicy: .unbounded) { continuation in
            let roots = self.roots
            let depth = self.depth
            let includeDocker = self.includeDocker
            let includeLargeFiles = self.includeLargeFiles

            let task = Task.detached(priority: .userInitiated) {
                func emit(_ update: ScanUpdate) {
                    continuation.yield(update)
                }
                func status(_ text: String, _ fraction: Double) {
                    emit(ScanUpdate(status: text, fraction: fraction))
                }
                func makeItems(_ pairs: [(Candidate, Int64)]) {
                    let items = pairs.compactMap { pair -> CleanItem? in
                        guard pair.1 > 0 else { return nil }
                        return pair.0.item(size: pair.1)
                    }
                    if !items.isEmpty {
                        emit(ScanUpdate(items: items))
                    }
                }

                func measure(_ candidates: [Candidate],
                             chunk: Int = 6,
                             from: Double,
                             to: Double,
                             label: String) async {
                    guard !candidates.isEmpty else { return }
                    var index = 0
                    var done = 0
                    while index < candidates.count {
                        if Task.isCancelled { return }
                        let slice = Array(candidates[index..<min(index + chunk, candidates.count)])
                        let pairs = await withTaskGroup(of: (Candidate, Int64).self) { group -> [(Candidate, Int64)] in
                            for candidate in slice {
                                group.addTask {
                                    (candidate, DiskSize.bytes(at: candidate.url))
                                }
                            }
                            var output: [(Candidate, Int64)] = []
                            for await pair in group { output.append(pair) }
                            return output
                        }
                        makeItems(pairs)
                        index += slice.count
                        done += slice.count
                        let fraction = from + (to - from) * Double(done) / Double(candidates.count)
                        emit(ScanUpdate(status: "\(label) \(done)/\(candidates.count)", fraction: fraction))
                    }
                }

                // 1. Package manager caches
                status("Mencari cache package manager…", 0.02)
                let cacheCandidates = Self.cacheCandidates()
                emit(ScanUpdate(status: "Menghitung ukuran cache…", fraction: 0.04))
                await measure(cacheCandidates, from: 0.04, to: 0.24, label: "Cache package")

                // 2. Project artifacts
                status("Memindai artefak proyek…", 0.26)
                let projectCandidates = ProjectDiscovery.artifacts(roots: roots, depth: depth)
                if projectCandidates.isEmpty {
                    emit(ScanUpdate(status: "Tidak ada artefak proyek ditemukan", fraction: 0.40))
                } else {
                    status("Menghitung ukuran \(projectCandidates.count) artefak proyek…", 0.28)
                    await measure(projectCandidates, from: 0.28, to: 0.52, label: "Artefak proyek")
                }

                // 3. Xcode
                status("Memeriksa Xcode & simulator…", 0.54)
                let xcodeCandidates = Self.xcodeCandidates()
                await measure(xcodeCandidates, from: 0.55, to: 0.66, label: "Xcode")
                if let simulatorItem = Self.unavailableSimulatorsItem() {
                    emit(ScanUpdate(items: [simulatorItem]))
                }

                // 4. App caches
                status("Menghitung cache aplikasi…", 0.68)
                let appCacheItems = Self.appCacheItems()
                if !appCacheItems.isEmpty {
                    emit(ScanUpdate(items: appCacheItems))
                }

                // 5. Trash
                status("Memeriksa Trash…", 0.78)
                if let trash = Self.trashItem() {
                    emit(ScanUpdate(items: [trash]))
                }

                // 6. Large & old files
                if includeLargeFiles {
                    status("Mencari file besar & lama…", 0.82)
                    let largeItems = Self.largeFileItems()
                    if !largeItems.isEmpty {
                        emit(ScanUpdate(items: largeItems))
                    }
                }

                // 7. Docker
                if includeDocker {
                    status("Memeriksa Docker…", 0.90)
                    let dockerItems = DockerScanner.scan()
                    if !dockerItems.isEmpty {
                        emit(ScanUpdate(items: dockerItems))
                    }
                }

                guard !Task.isCancelled else { return }
                emit(ScanUpdate(status: "Pemindaian selesai", fraction: 1.0, finished: true))
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: - Package caches

    private static func cacheCandidates() -> [Candidate] {
        var candidates: [Candidate] = []

        func add(_ path: String, _ name: String, _ note: String,
                 safety: Safety = .safe, symbol: String,
                 category: CleanCategory = .packageCaches) {
            let url = Paths.expand(path)
            guard Paths.exists(url) else { return }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            candidates.append(Candidate(
                url: url, name: name, note: note,
                category: category, safety: safety, symbol: symbol, modified: modified
            ))
        }

        add("~/.npm/_cacache", "npm cache", "Dibuat ulang saat npm install", symbol: "shippingbox.fill")
        add("~/Library/Caches/Yarn", "Yarn cache", "Dibuat ulang saat yarn install", symbol: "shippingbox.fill")
        add("~/Library/pnpm/store", "pnpm store", "Dibuat ulang saat pnpm install", symbol: "shippingbox.fill")
        add("~/.bun/install/cache", "Bun cache", "Dibuat ulang saat bun install", symbol: "shippingbox.fill")
        add("~/.pub-cache", "Dart & Flutter pub cache", "Package diunduh ulang saat pub get", symbol: "bird.fill")
        add("~/.gradle/caches", "Gradle cache", "Dependency diunduh ulang saat build", symbol: "gearshape.2.fill")
        add("~/Library/Caches/CocoaPods", "CocoaPods cache", "Pod diunduh ulang saat pod install", symbol: "square.stack.3d.up.fill")
        add("~/Library/Caches/org.swift.swiftpm", "SwiftPM cache", "Dibuat ulang saat resolve package", symbol: "swift")
        add("~/Library/org.swift.swiftpm", "SwiftPM shared cache", "Repository package diunduh ulang", symbol: "swift")
        add("~/.cargo/registry", "Cargo registry cache", "Crate diunduh ulang saat build", symbol: "gearshape.2.fill")
        add("~/.cargo/git", "Cargo git cache", "Dibuat ulang saat build", symbol: "gearshape.2.fill")
        add("~/Library/Caches/go-build", "Go build cache", "Dibuat ulang saat go build", symbol: "gearshape.2.fill")
        add("~/Library/Caches/Homebrew", "Homebrew download cache", "Unduhan diambil ulang saat brew install", symbol: "mug.fill")
        add("~/Library/Logs", "Log aplikasi", "Log lama dari berbagai aplikasi", safety: .caution,
            symbol: "doc.text.fill", category: .appCaches)

        return candidates
    }

    // MARK: - Xcode

    private static func xcodeCandidates() -> [Candidate] {
        var candidates: [Candidate] = []
        let fm = FileManager.default

        func add(_ url: URL, _ name: String, _ note: String,
                 safety: Safety = .safe, symbol: String) {
            guard Paths.exists(url) else { return }
            let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            candidates.append(Candidate(
                url: url, name: name, note: note,
                category: .xcode, safety: safety, symbol: symbol, modified: modified
            ))
        }

        let developer = Paths.inHome("Library/Developer")
        let derivedData = developer.appendingPathComponent("Xcode/DerivedData")

        if let children = try? fm.contentsOfDirectory(
            at: derivedData,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for child in children {
                let isDir = (try? child.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
                guard isDir else { continue }
                let modified = (try? child.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                candidates.append(Candidate(
                    url: child,
                    name: Self.stripDerivedDataHash(child.lastPathComponent),
                    note: "DerivedData",
                    category: .xcode,
                    safety: .safe,
                    symbol: "hammer.fill",
                    modified: modified
                ))
            }
        }

        add(developer.appendingPathComponent("Xcode/Archives"),
            "Xcode Archives",
            "Arsip build & dSYM — simpan jika masih butuh simbol crash",
            safety: .caution, symbol: "archivebox.fill")
        add(developer.appendingPathComponent("Xcode/iOS DeviceSupport"),
            "iOS Device Support",
            "Simbol perangkat, diunduh ulang saat perangkat terhubung",
            safety: .caution, symbol: "iphone")
        add(developer.appendingPathComponent("CoreSimulator/Caches"),
            "Simulator caches",
            "Cache runtime simulator", symbol: "cpu.fill")
        add(developer.appendingPathComponent("XCTestDevices"),
            "XCTest devices",
            "Cache pengujian Xcode", symbol: "testtube.2")
        add(developer.appendingPathComponent("Xcode/UserData/Previews"),
            "SwiftUI Previews",
            "Cache preview yang dibuat ulang otomatis", symbol: "eye.fill")
        add(Paths.inHome("Library/Caches/com.apple.dt.Xcode"),
            "Xcode cache",
            "Index & cache, dibuat ulang saat Xcode dibuka", symbol: "hammer.fill")

        return candidates
    }

    private static func stripDerivedDataHash(_ name: String) -> String {
        guard let range = name.range(of: "-[a-z0-9]{18,}$", options: [.regularExpression, .caseInsensitive]) else {
            return name
        }
        return String(name[..<range.lowerBound])
    }

    private static func unavailableSimulatorsItem() -> CleanItem? {
        let result = Shell.run("/usr/bin/xcrun", ["simctl", "list", "devices", "unavailable", "-j"], timeout: 25)
        guard result.succeeded,
              let data = result.stdout.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let devices = root["devices"] as? [String: Any] else { return nil }

        var count = 0
        for (_, value) in devices {
            if let list = value as? [[String: Any]] { count += list.count }
        }
        guard count > 0 else { return nil }

        return CleanItem(
            id: "simctl:unavailable",
            name: "Simulator tidak tersedia",
            path: "xcrun simctl delete unavailable",
            note: "\(count) perangkat simulator yatim",
            category: .xcode,
            safety: .safe,
            size: 0,
            modified: nil,
            symbol: "desktopcomputer",
            action: .simulatorCleanup
        )
    }

    // MARK: - App caches

    private static func appCacheItems() -> [CleanItem] {
        let caches = Paths.inHome("Library/Caches")
        let excluded: Set<String> = [
            "com.bayu.cleanmac",
            "com.apple.dt.Xcode",
            "org.swift.swiftpm",
            "CocoaPods",
            "Yarn",
            "Homebrew",
            "go-build",
            "pip"
        ]

        let entries = DiskSize.childSizes(of: caches)
            .filter { $0.size >= 200 * 1024 * 1024 }
            .filter { !excluded.contains($0.url.lastPathComponent) }
            .filter { !$0.url.lastPathComponent.hasPrefix("com.bayu.cleanmac") }
            .sorted { $0.size > $1.size }
            .prefix(12)

        return entries.map { entry in
            let modified = (try? entry.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return CleanItem(
                id: "trash:\(entry.url.path)",
                name: entry.url.lastPathComponent,
                path: Paths.abbreviate(entry.url),
                note: "Cache aplikasi",
                category: .appCaches,
                safety: .caution,
                size: entry.size,
                modified: modified,
                symbol: "square.stack.3d.up.fill",
                action: .trash([entry.url])
            )
        }
    }

    // MARK: - Trash

    private static func trashItem() -> CleanItem? {
        let trash = Paths.inHome(".Trash")
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: trash, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ), !children.isEmpty else { return nil }

        let size = DiskSize.bytes(at: trash)
        return CleanItem(
            id: "empty-trash",
            name: "Trash",
            path: "~/.Trash",
            note: "\(children.count) item • dikosongkan permanen",
            category: .trash,
            safety: .caution,
            size: size,
            modified: nil,
            symbol: "trash.fill",
            action: .emptyTrash
        )
    }

    // MARK: - Large & old files

    private static func largeFileItems() -> [CleanItem] {
        let folders = ["Desktop", "Downloads", "Movies"].map { Paths.inHome($0) }
        var results: [CleanItem] = []

        for folder in folders {
            guard Paths.exists(folder) else { continue }

            // `find` scans far faster than FileManager's enumerator (one stat per entry in C).
            // Depth 3, skip bundles, only big files untouched for 45+ days.
            let result = Shell.run("/usr/bin/find", [
                folder.path,
                "-maxdepth", "3",
                "(", "-name", "*.app", "-o", "-name", "*.photoslibrary", "-o", "-name", "*.fcpbundle",
                "-o", "-name", "*.logicx", "-o", "-name", "*.framework", "-o", "-name", "*.xcarchive", ")",
                "-prune",
                "-o", "-type", "f",
                "-size", "+307200k",
                "-mtime", "+45",
                "-print0"
            ], timeout: 240)

            for path in result.stdout.split(separator: "\0") {
                let url = URL(fileURLWithPath: String(path))
                let values = try? url.resourceValues(forKeys: [
                    .isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey,
                    .contentModificationDateKey, .isPackageKey
                ])
                guard let values,
                      values.isRegularFile == true,
                      values.isPackage != true
                else { continue }

                let size = Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
                guard size > 0 else { continue }
                let modified = values.contentModificationDate

                results.append(CleanItem(
                    id: "trash:\(url.path)",
                    name: url.lastPathComponent,
                    path: Paths.abbreviate(url),
                    note: "Terakhir diubah \(DateText.short(modified) ?? "-")",
                    category: .largeFiles,
                    safety: .caution,
                    size: size,
                    modified: modified,
                    symbol: Self.fileSymbol(for: url),
                    action: .trash([url])
                ))
            }
        }

        return results.sorted { $0.size > $1.size }.prefix(25).map { $0 }
    }

    private static func fileSymbol(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mp4", "mov", "mkv", "avi", "m4v": return "film.fill"
        case "zip", "rar", "7z", "tar", "gz": return "doc.zipper"
        case "dmg", "iso", "pkg": return "externaldrive.fill"
        case "pdf": return "doc.richtext.fill"
        default: return "doc.fill"
        }
    }
}
