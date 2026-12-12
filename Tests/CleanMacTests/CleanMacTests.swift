import XCTest
@testable import CleanMac

final class CleanMacTests: XCTestCase {
    // MARK: - Helpers

    private func makeItem(
        _ id: String,
        name: String,
        size: Int64 = 0,
        modified: Date? = nil,
        category: CleanCategory = .projectArtifacts,
        safety: Safety = .safe,
        action: CleanAction? = nil
    ) -> CleanItem {
        CleanItem(
            id: id,
            name: name,
            path: "~/projects/\(name)",
            note: "",
            category: category,
            safety: safety,
            size: size,
            modified: modified,
            symbol: "shippingbox.fill",
            action: action ?? .trash([Paths.expand("~/projects/\(name)")])
        )
    }

    // MARK: - Docker sizes

    func testDockerSizeParsing() {
        XCTAssertEqual(DockerScanner.parseDockerSize("1.23GB"), 1_230_000_000)
        XCTAssertEqual(DockerScanner.parseDockerSize("512MB (5%)"), 512_000_000)
        XCTAssertEqual(DockerScanner.parseDockerSize("2TB"), 2_000_000_000_000)
        XCTAssertEqual(DockerScanner.parseDockerSize("128kB"), 128_000)
        XCTAssertEqual(DockerScanner.parseDockerSize("0B"), 0)
        XCTAssertEqual(DockerScanner.parseDockerSize("—"), 0)
    }

    // MARK: - Path safety

    func testSafeToRemoveInsideHome() {
        XCTAssertTrue(Cleaner.isSafeToRemove(Paths.inHome("projects/demo/node_modules")))
        XCTAssertTrue(Cleaner.isSafeToRemove(Paths.inHome("Downloads/old.zip")))
        XCTAssertTrue(Cleaner.isSafeToRemove(Paths.inHome(".pub-cache")))
    }

    func testSafeToRemoveRejectsProtectedPaths() {
        XCTAssertFalse(Cleaner.isSafeToRemove(Paths.home))
        XCTAssertFalse(Cleaner.isSafeToRemove(Paths.inHome("Library")))
        XCTAssertFalse(Cleaner.isSafeToRemove(Paths.inHome("Library/Keychains/login.keychain")))
        XCTAssertFalse(Cleaner.isSafeToRemove(Paths.inHome("Library/Application Support/App")))
        XCTAssertFalse(Cleaner.isSafeToRemove(Paths.inHome(".ssh/id_ed25519")))
        XCTAssertFalse(Cleaner.isSafeToRemove(URL(fileURLWithPath: "/etc/hosts")))
        XCTAssertFalse(Cleaner.isSafeToRemove(URL(fileURLWithPath: "/tmp")))
    }

    func testExternalProjectRoots() {
        let root = URL(fileURLWithPath: "/Volumes/Data/projects", isDirectory: true)

        XCTAssertTrue(Cleaner.isSafeToRemove(
            URL(fileURLWithPath: "/Volumes/Data/projects/demo/node_modules"),
            allowedRoots: [root]
        ))
        XCTAssertFalse(Cleaner.isSafeToRemove(
            URL(fileURLWithPath: "/Volumes/Data/other/file"),
            allowedRoots: [root]
        ))
        XCTAssertFalse(Cleaner.isSafeToRemove(
            URL(fileURLWithPath: "/Volumes/Data/projects"),
            allowedRoots: [root]
        ))
        XCTAssertFalse(Cleaner.isSafeToRemove(
            URL(fileURLWithPath: "/Volumes/Data/projects/demo/node_modules")
        ))
        XCTAssertFalse(Cleaner.isSafeToRemove(
            URL(fileURLWithPath: "/Volumes/Data/file"),
            allowedRoots: [URL(fileURLWithPath: "/Volumes")]
        ))
    }

    func testRootValidation() {
        XCTAssertTrue(AppSettings.isAcceptableRoot(URL(fileURLWithPath: "/Volumes/Data/projects")))
        XCTAssertTrue(AppSettings.isAcceptableRoot(Paths.inHome("projects")))
        XCTAssertFalse(AppSettings.isAcceptableRoot(URL(fileURLWithPath: "/")))
        XCTAssertFalse(AppSettings.isAcceptableRoot(URL(fileURLWithPath: "/Volumes")))
        XCTAssertFalse(AppSettings.isAcceptableRoot(URL(fileURLWithPath: "/Users")))
        XCTAssertFalse(AppSettings.isAcceptableRoot(Paths.home))
    }

    // MARK: - Sorting

    func testSortModes() {
        let alpha = makeItem("a", name: "Alpha", size: 10, modified: Date(timeIntervalSince1970: 300))
        let beta = makeItem("b", name: "beta", size: 200, modified: Date(timeIntervalSince1970: 100))
        let gamma = makeItem("c", name: "Gamma", size: 100, modified: nil)
        let items = [alpha, beta, gamma]

        XCTAssertEqual(SortMode.sizeDesc.sorted(items).map(\.id), ["b", "c", "a"])
        XCTAssertEqual(SortMode.sizeAsc.sorted(items).map(\.id), ["a", "c", "b"])
        XCTAssertEqual(SortMode.nameAsc.sorted(items).map(\.id), ["a", "b", "c"])
        XCTAssertEqual(SortMode.nameDesc.sorted(items).map(\.id), ["c", "b", "a"])
        XCTAssertEqual(SortMode.modifiedDesc.sorted(items).map(\.id), ["a", "b", "c"])
        XCTAssertEqual(SortMode.modifiedAsc.sorted(items).map(\.id), ["c", "b", "a"])
    }

    func testSortIsDeterministicForEqualSizes() {
        let a = makeItem("a", name: "Alpha", size: 10)
        let b = makeItem("b", name: "beta", size: 10)
        XCTAssertEqual(SortMode.sizeDesc.sorted([b, a]).map(\.id), ["a", "b"])
        XCTAssertEqual(SortMode.sizeAsc.sorted([b, a]).map(\.id), ["a", "b"])
    }

    // MARK: - Snapshot

    func testSnapshotRoundTrip() throws {
        let docker = makeItem(
            "docker-image",
            name: "Image tidak terpakai",
            size: 1_000,
            category: .docker,
            safety: .caution,
            action: .docker(executable: "/opt/homebrew/bin/docker", arguments: ["image", "prune", "-a", "-f"])
        )
        let trash = CleanItem(
            id: "empty-trash",
            name: "Trash",
            path: "~/.Trash",
            note: "2 item",
            category: .trash,
            safety: .caution,
            size: 2_000,
            modified: nil,
            symbol: "trash.fill",
            action: .emptyTrash
        )

        let original = ScanSnapshot(
            scannedAt: Date(timeIntervalSince1970: 1_700_000_000),
            items: [docker, trash],
            disk: DiskInfo(total: 100_000, free: 40_000)
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(original)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(ScanSnapshot.self, from: data)

        XCTAssertEqual(decoded.items.count, 2)
        XCTAssertEqual(decoded.disk.total, 100_000)
        XCTAssertEqual(decoded.disk.free, 40_000)
        XCTAssertEqual(decoded.scannedAt, original.scannedAt)

        switch decoded.items[0].action {
        case .docker(let executable, let arguments):
            XCTAssertEqual(executable, "/opt/homebrew/bin/docker")
            XCTAssertEqual(arguments, ["image", "prune", "-a", "-f"])
        default:
            XCTFail("Docker action did not survive the round trip")
        }

        guard case .emptyTrash = decoded.items[1].action else {
            return XCTFail("Trash action did not survive the round trip")
        }
    }

    // MARK: - Reports

    func testCleanReportSeparatesTrashFromFreedSpace() {
        var report = CleanReport()
        report.trashedCount = 2
        report.trashedSize = 3_000
        report.freed = 1_000

        XCTAssertTrue(report.usedTrash)
        XCTAssertEqual(report.freedText, ByteCount.format(1_000))
        XCTAssertEqual(report.trashedText, ByteCount.format(3_000))
    }
}
