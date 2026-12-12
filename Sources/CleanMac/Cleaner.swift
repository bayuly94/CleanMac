import Foundation

enum CleanError: LocalizedError {
    case outsideHome
    case protectedPath(String)
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .outsideHome:
            return "Path di luar folder home atau folder proyek yang diizinkan."
        case .protectedPath(let path):
            return "\(path) dilindungi dan tidak boleh dihapus."
        case .commandFailed(let message):
            return message
        }
    }
}

enum Cleaner {
    typealias Progress = @MainActor @Sendable (String) -> Void

    static func clean(items: [CleanItem],
                      permanent: Bool,
                      allowedRoots: [URL] = [],
                      progress: @escaping Progress) async -> CleanReport {
        await Task.detached(priority: .userInitiated) {
            var report = CleanReport()

            // Empty old Trash first, so items trashed during this run stay recoverable.
            let ordered = items.filter(isEmptyTrash) + items.filter { !isEmptyTrash($0) }

            for (index, item) in ordered.enumerated() {
                if Task.isCancelled { break }
                await progress("Membersihkan \(item.name) • \(index + 1) dari \(ordered.count)")

                do {
                    try perform(item, permanent: permanent, allowedRoots: allowedRoots)
                    report.removedIDs.insert(item.id)
                    if movesToTrash(item, permanent: permanent) {
                        report.trashedCount += 1
                        report.trashedSize += item.size
                    } else {
                        report.freed += item.size
                    }
                } catch {
                    report.failures.append(CleanFailure(
                        id: item.id,
                        name: item.name,
                        message: Self.shortMessage(error.localizedDescription)
                    ))
                }
            }

            await progress("Memperbarui ruang disk…")
            return report
        }.value
    }

    /// True when a successful run only moved the item into Trash (space is not free yet).
    private static func movesToTrash(_ item: CleanItem, permanent: Bool) -> Bool {
        guard !permanent else { return false }
        if case .trash = item.action { return true }
        return false
    }

    private static func isEmptyTrash(_ item: CleanItem) -> Bool {
        if case .emptyTrash = item.action { return true }
        return false
    }

    private static func perform(_ item: CleanItem, permanent: Bool, allowedRoots: [URL]) throws {
        switch item.action {
        case .trash(let urls):
            try remove(urls, permanent: permanent, allowedRoots: allowedRoots)
        case .delete(let urls):
            try remove(urls, permanent: true, allowedRoots: allowedRoots)
        case .emptyTrash:
            try emptyTrash()
        case .docker(let executable, let arguments):
            let result = Shell.run(executable, arguments, timeout: 300)
            guard result.succeeded else {
                throw CleanError.commandFailed(shortMessage(result.stderr.isEmpty ? result.stdout : result.stderr))
            }
        case .simulatorCleanup:
            let result = Shell.run("/usr/bin/xcrun", ["simctl", "delete", "unavailable"], timeout: 300)
            guard result.succeeded else {
                throw CleanError.commandFailed(shortMessage(result.stderr))
            }
        }
    }

    private static func remove(_ urls: [URL], permanent: Bool, allowedRoots: [URL]) throws {
        for url in urls {
            let path = url.standardizedFileURL.path
            guard FileManager.default.fileExists(atPath: path) else { continue }
            guard isSafeToRemove(url, allowedRoots: allowedRoots) else {
                throw CleanError.protectedPath(Paths.abbreviate(url))
            }
            if permanent {
                try FileManager.default.removeItem(at: url)
            } else {
                try FileManager.default.trashItem(at: url, resultingItemURL: nil)
            }
        }
    }

    private static func emptyTrash() throws {
        let trash = Paths.inHome(".Trash")
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: trash, includingPropertiesForKeys: nil, options: []
        ) else { return }

        var firstError: Error?
        for child in children {
            do {
                try FileManager.default.removeItem(at: child)
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        if let firstError { throw firstError }
    }

    /// Guards against ever deleting something outside the home folder, outside a
    /// project root the user explicitly added, or inside a protected area.
    static func isSafeToRemove(_ url: URL, allowedRoots: [URL] = []) -> Bool {
        let home = Paths.home.path
        let path = url.standardizedFileURL.path

        guard !path.contains("/../") else { return false }

        if path.hasPrefix(home + "/") {
            let exactDenied = [
                "Library", "Library/Application Support", "Library/Caches",
                "Desktop", "Documents", "Downloads", "Movies", "Music", "Pictures",
                "Library/Preferences", "Library/Keychains", ".ssh", ".gnupg"
            ]
            for relative in exactDenied where path == home + "/" + relative {
                return false
            }

            let prefixDenied = [
                "Library/Keychains", "Library/Mail", "Library/Messages", "Library/Safari",
                "Library/Preferences", "Library/Containers", "Library/Group Containers",
                "Library/CloudStorage", "Library/Mobile Documents", "Library/Application Support",
                ".ssh", ".gnupg"
            ]
            for relative in prefixDenied {
                let denied = home + "/" + relative
                if path == denied || path.hasPrefix(denied + "/") { return false }
            }

            return true
        }

        // Outside the home folder, only paths below a configured project root are valid.
        // This makes project folders on external volumes work without opening up the
        // whole file system.
        guard !allowedRoots.isEmpty else { return false }
        let candidates = normalizedPaths(for: url)

        for root in allowedRoots {
            for rootPath in normalizedPaths(for: root) where isAcceptableRoot(rootPath) {
                for candidate in candidates where candidate.hasPrefix(rootPath + "/") {
                    return true
                }
            }
        }
        return false
    }

    private static func normalizedPaths(for url: URL) -> [String] {
        let standardized = url.standardizedFileURL.path
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL.path
        return standardized == resolved ? [standardized] : [standardized, resolved]
    }

    private static func isAcceptableRoot(_ path: String) -> Bool {
        let denied = [
            "/", "/Users", "/Volumes", "/System", "/Library", "/Applications",
            "/private", "/tmp", "/opt", "/usr", "/bin", "/sbin", "/etc", "/var",
            Paths.home.path
        ]
        guard !denied.contains(path) else { return false }
        return path.split(separator: "/").count >= 2
    }

    private static func shortMessage(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Perintah gagal dijalankan." }
        return String(trimmed.prefix(240))
    }
}
