import Foundation

struct Scanner: Sendable {
    let roots: [URL]
    let includeDocker: Bool
    let includeLargeFiles: Bool
    let depth: Int

    func scan(controller: ScanController) -> AsyncStream<ScanUpdate> {
        AsyncStream(bufferingPolicy: .unbounded) { continuation in
            let roots = self.roots
            let depth = self.depth
            let includeDocker = self.includeDocker
            let includeLargeFiles = self.includeLargeFiles

            let task = Task.detached(priority: .userInitiated) {
                let emit: @Sendable (ScanUpdate) -> Void = { update in
                    continuation.yield(update)
                }
                let progress = ScanProgress(weights: [
                    "caches": 0.28,
                    "projects": 0.42,
                    "rest": 0.30
                ])

                emit(ScanUpdate(status: "Mencari cache package manager…", fraction: 0.01))

                // Package caches, project artifacts, and system caches are independent,
                // so they run at the same time instead of one after another.
                await withTaskGroup(of: Void.self) { group in
                    group.addTask {
                        await Self.scanPackageCaches(
                            controller: controller, emit: emit, progress: progress
                        )
                    }
                    group.addTask {
                        await Self.scanProjectArtifacts(
                            roots: roots, depth: depth,
                            controller: controller, emit: emit, progress: progress
                        )
                    }
                    group.addTask {
                        await Self.scanSystemCaches(
                            includeDocker: includeDocker,
                            includeLargeFiles: includeLargeFiles,
                            controller: controller, emit: emit, progress: progress
                        )
                    }
                }

                guard !controller.isCancelled, !Task.isCancelled else {
                    continuation.finish()
                    return
                }
                emit(ScanUpdate(status: "Pemindaian selesai", fraction: 1.0, finished: true))
                continuation.finish()
            }

            continuation.onTermination = { _ in
                controller.cancel()
                task.cancel()
            }
        }
    }

    // MARK: - Stages

    private static func scanPackageCaches(
        controller: ScanController,
        emit: @escaping @Sendable (ScanUpdate) -> Void,
        progress: ScanProgress
    ) async {
        let candidates = cacheCandidates()
        guard !controller.isCancelled else { return }
        let fraction = await progress.update("caches", 0.03)
        emit(ScanUpdate(status: "Menghitung ukuran cache…", fraction: fraction))
        await measure(
            candidates, controller: controller, stage: "caches", label: "Cache package",
            range: 0.05...1, emit: emit, progress: progress
        )
        _ = await progress.update("caches", 1)
    }

    private static func scanProjectArtifacts(
        roots: [URL],
        depth: Int,
        controller: ScanController,
        emit: @escaping @Sendable (ScanUpdate) -> Void,
        progress: ScanProgress
    ) async {
        let start = await progress.update("projects", 0.03)
        emit(ScanUpdate(status: "Memindai artefak proyek…", fraction: start))

        let candidates = ProjectDiscovery.artifacts(roots: roots, depth: depth)
        guard !controller.isCancelled else { return }

        if candidates.isEmpty {
            let fraction = await progress.update("projects", 1)
            emit(ScanUpdate(status: "Tidak ada artefak proyek ditemukan", fraction: fraction))
        } else {
            let fraction = await progress.update("projects", 0.05)
            emit(ScanUpdate(
                status: "Menghitung ukuran \(candidates.count) artefak proyek…",
                fraction: fraction
            ))
            await measure(
                candidates, controller: controller, stage: "projects", label: "Artefak proyek",
                range: 0.06...1, emit: emit, progress: progress
            )
            _ = await progress.update("projects", 1)
        }
    }

    private static func scanSystemCaches(
        includeDocker: Bool,
        includeLargeFiles: Bool,
        controller: ScanController,
        emit: @escaping @Sendable (ScanUpdate) -> Void,
        progress: ScanProgress
    ) async {
        var fraction = await progress.update("rest", 0.02)
        emit(ScanUpdate(status: "Memeriksa Xcode & simulator…", fraction: fraction))

        let xcodeCandidates = xcodeCandidates()
        await measure(
            xcodeCandidates, controller: controller, stage: "rest", label: "Xcode",
            range: 0.04...0.45, emit: emit, progress: progress
        )
        if !controller.isCancelled,
           let simulatorItem = unavailableSimulatorsItem(controller: controller) {
            emit(ScanUpdate(items: [simulatorItem]))
        }

        fraction = await progress.update("rest", 0.5)
        emit(ScanUpdate(status: "Menghitung cache aplikasi…", fraction: fraction))
        if !controller.isCancelled {
            let appItems = appCacheItems(controller: controller)
            if !appItems.isEmpty { emit(ScanUpdate(items: appItems)) }
        }

        fraction = await progress.update("rest", 0.62)
        emit(ScanUpdate(status: "Memeriksa Trash…", fraction: fraction))
        if !controller.isCancelled, let trash = trashItem(controller: controller) {
            emit(ScanUpdate(items: [trash]))
        }

        if includeLargeFiles {
            fraction = await progress.update("rest", 0.70)
            emit(ScanUpdate(status: "Mencari file besar & lama…", fraction: fraction))
            if !controller.isCancelled {
                let largeItems = largeFileItems(controller: controller)
                if !largeItems.isEmpty { emit(ScanUpdate(items: largeItems)) }
            }
        }

        if includeDocker {
            fraction = await progress.update("rest", 0.88)
            emit(ScanUpdate(status: "Memeriksa Docker…", fraction: fraction))
            if !controller.isCancelled {
                let dockerItems = DockerScanner.scan(controller: controller)
                if !dockerItems.isEmpty { emit(ScanUpdate(items: dockerItems)) }
            }
        }

        _ = await progress.update("rest", 1)
    }

    private static func measure(
        _ candidates: [Candidate],
        chunk: Int = 4,
        controller: ScanController,
        stage: String,
        label: String,
        range: ClosedRange<Double>,
        emit: @escaping @Sendable (ScanUpdate) -> Void,
        progress: ScanProgress
    ) async {
        guard !candidates.isEmpty else { return }
        var index = 0

        while index < candidates.count {
            if controller.isCancelled || Task.isCancelled { return }

            let slice = Array(candidates[index..<min(index + chunk, candidates.count)])
            let pairs = await withTaskGroup(of: (Candidate, Int64).self) { group -> [(Candidate, Int64)] in
                for candidate in slice {
                    group.addTask {
                        (candidate, DiskSize.bytes(at: candidate.url, controller: controller))
                    }
                }
                var output: [(Candidate, Int64)] = []
                for await pair in group { output.append(pair) }
                return output
            }

            let items = pairs.compactMap { pair -> CleanItem? in
                guard pair.1 > 0 else { return nil }
                return pair.0.item(size: pair.1)
            }
            if !items.isEmpty {
                emit(ScanUpdate(items: items))
            }

            index += slice.count
            let done = Double(index) / Double(candidates.count)
            let local = range.lowerBound + (range.upperBound - range.lowerBound) * done
            let fraction = await progress.update(stage, local)
            emit(ScanUpdate(status: "\(label) \(index)/\(candidates.count)", fraction: fraction))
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

    private static func unavailableSimulatorsItem(controller: ScanController) -> CleanItem? {
        let result = Shell.run(
            "/usr/bin/xcrun",
            ["simctl", "list", "devices", "unavailable", "-j"],
            timeout: 25,
            controller: controller
        )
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

    private static func appCacheItems(controller: ScanController) -> [CleanItem] {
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

        let entries = DiskSize.childSizes(of: caches, controller: controller)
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

    private static func trashItem(controller: ScanController) -> CleanItem? {
        let trash = Paths.inHome(".Trash")
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: trash, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        ), !children.isEmpty else { return nil }

        let size = DiskSize.bytes(at: trash, controller: controller)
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

    private static func largeFileItems(controller: ScanController) -> [CleanItem] {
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
            ], timeout: 240, controller: controller)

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
