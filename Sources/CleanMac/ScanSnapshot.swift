import Foundation

/// Result of the most recent completed scan, kept on disk so the window can show
/// something useful immediately instead of an empty list while scanning.
struct ScanSnapshot: Codable, Sendable {
    static let currentVersion = 1

    var version: Int = ScanSnapshot.currentVersion
    var scannedAt: Date
    var items: [CleanItem]
    var disk: DiskInfo
}

enum SnapshotStore {
    static var fileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? Paths.inHome("Library/Application Support")
        return support
            .appendingPathComponent("CleanMac", isDirectory: true)
            .appendingPathComponent("last-scan.json")
    }

    static func load() -> ScanSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        guard let snapshot = try? decoder.decode(ScanSnapshot.self, from: data),
              snapshot.version <= ScanSnapshot.currentVersion,
              !snapshot.items.isEmpty
        else { return nil }
        return snapshot
    }

    static func save(_ snapshot: ScanSnapshot) {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(snapshot)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Caching is best-effort; a failure must never break scanning.
        }
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
    }

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
