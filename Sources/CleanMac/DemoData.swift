import Foundation

/// Fake data for documentation screenshots. Enabled with `--demo`.
/// No real paths are shown, and cleaning/reveal are disabled in this mode.
enum DemoMode {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("--demo")
    }

    static var forceLightAppearance: Bool {
        ProcessInfo.processInfo.arguments.contains("--light")
    }

    static var disk: DiskInfo {
        DiskInfo(total: 494_384_795_648, free: 128_849_018_880)
    }

    static var selectedIDs: Set<String> {
        ["demo:gradle", "demo:derived", "demo:node-contoh"]
    }

    static func items() -> [CleanItem] {
        let now = Date()
        func days(_ value: Int) -> Date { now.addingTimeInterval(-Double(value) * 86_400) }

        return [
            item(
                id: "demo:gradle",
                name: "Gradle cache",
                note: "Dependency diunduh ulang saat build",
                path: "~/.gradle/caches",
                category: .packageCaches,
                safety: .safe,
                size: 6_871_947_674,
                modified: days(3),
                symbol: "archivebox.fill"
            ),
            item(
                id: "demo:docker-image",
                name: "Image tidak terpakai",
                note: "16 dari 37 image tidak dipakai container",
                path: "docker image prune -a",
                category: .docker,
                safety: .caution,
                size: 4_294_967_296,
                modified: nil,
                symbol: "photo.stack.fill",
                action: .docker(executable: "/usr/local/bin/docker", arguments: ["image", "prune", "-a", "-f"])
            ),
            item(
                id: "demo:derived",
                name: "ContohApp",
                note: "DerivedData",
                path: "~/Library/Developer/Xcode/DerivedData/ContohApp-abc123",
                category: .xcode,
                safety: .safe,
                size: 3_435_973_837,
                modified: days(1),
                symbol: "hammer.fill"
            ),
            item(
                id: "demo:docker-container",
                name: "Container berhenti",
                note: "15 dari 25 container tidak berjalan",
                path: "docker container prune",
                category: .docker,
                safety: .safe,
                size: 2_576_980_377,
                modified: nil,
                symbol: "shippingbox.and.arrow.backward.fill",
                action: .docker(executable: "/usr/local/bin/docker", arguments: ["container", "prune", "-f"])
            ),
            item(
                id: "demo:pub",
                name: "Dart & Flutter pub cache",
                note: "Package diunduh ulang saat pub get",
                path: "~/.pub-cache",
                category: .packageCaches,
                safety: .safe,
                size: 2_469_606_195,
                modified: days(2),
                symbol: "bird.fill"
            ),
            item(
                id: "demo:archives",
                name: "Xcode Archives",
                note: "Arsip build & dSYM — simpan jika masih butuh simbol crash",
                path: "~/Library/Developer/Xcode/Archives",
                category: .xcode,
                safety: .caution,
                size: 2_254_857_830,
                modified: days(30),
                symbol: "archivebox.fill"
            ),
            item(
                id: "demo:npm",
                name: "npm cache",
                note: "Dibuat ulang saat npm install",
                path: "~/.npm/_cacache",
                category: .packageCaches,
                safety: .safe,
                size: 1_932_735_283,
                modified: days(4),
                symbol: "archivebox.fill"
            ),
            item(
                id: "demo:flutter-build",
                name: "aplikasi-kasir",
                note: "Flutter build",
                path: "~/projects/aplikasi-kasir/build",
                category: .projectArtifacts,
                safety: .safe,
                size: 1_610_612_736,
                modified: days(9),
                symbol: "hammer.fill"
            ),
            item(
                id: "demo:node-contoh",
                name: "contoh-app",
                note: "node_modules",
                path: "~/projects/contoh-app/node_modules",
                category: .projectArtifacts,
                safety: .safe,
                size: 1_288_490_188,
                modified: days(12),
                symbol: "shippingbox.fill"
            ),
            item(
                id: "demo:video",
                name: "rekaman-webinar-2024.mp4",
                note: "Terakhir diubah 12 Feb 2026",
                path: "~/Movies/rekaman-webinar-2024.mp4",
                category: .largeFiles,
                safety: .caution,
                size: 1_181_116_006,
                modified: days(120),
                symbol: "film.fill"
            ),
            item(
                id: "demo:node-toko",
                name: "toko-online",
                note: "node_modules",
                path: "~/projects/toko-online/node_modules",
                category: .projectArtifacts,
                safety: .safe,
                size: 986_500_096,
                modified: days(6),
                symbol: "shippingbox.fill"
            ),
            item(
                id: "demo:pods",
                name: "CocoaPods cache",
                note: "Pod diunduh ulang saat pod install",
                path: "~/Library/Caches/CocoaPods",
                category: .packageCaches,
                safety: .safe,
                size: 904_921_088,
                modified: days(15),
                symbol: "square.stack.3d.up.fill"
            ),
            item(
                id: "demo:node-dashboard",
                name: "dashboard-admin",
                note: "node_modules",
                path: "~/projects/dashboard-admin/node_modules",
                category: .projectArtifacts,
                safety: .safe,
                size: 845_152_256,
                modified: days(20),
                symbol: "shippingbox.fill"
            ),
            item(
                id: "demo:trash",
                name: "Trash",
                note: "8 item • dikosongkan permanen",
                path: "~/.Trash",
                category: .trash,
                safety: .caution,
                size: 738_197_504,
                modified: nil,
                symbol: "trash.fill",
                action: .emptyTrash
            ),
            item(
                id: "demo:next",
                name: "company-profile",
                note: ".next",
                path: "~/projects/company-profile/.next",
                category: .projectArtifacts,
                safety: .safe,
                size: 734_003_200,
                modified: days(5),
                symbol: "chevron.left.forwardslash.chevron.right"
            ),
            item(
                id: "demo:zip",
                name: "arsip-proyek-lama.zip",
                note: "Terakhir diubah 3 Mar 2026",
                path: "~/Downloads/arsip-proyek-lama.zip",
                category: .largeFiles,
                safety: .caution,
                size: 671_088_640,
                modified: days(90),
                symbol: "doc.zipper"
            ),
            item(
                id: "demo:swiftpm",
                name: "notes-app",
                note: "SwiftPM build",
                path: "~/Developer/notes-app/.build",
                category: .projectArtifacts,
                safety: .safe,
                size: 587_202_560,
                modified: days(7),
                symbol: "swift"
            ),
            item(
                id: "demo:modulecache",
                name: "ModuleCache.noindex",
                note: "DerivedData",
                path: "~/Library/Developer/Xcode/DerivedData/ModuleCache.noindex",
                category: .xcode,
                safety: .safe,
                size: 482_344_960,
                modified: days(1),
                symbol: "hammer.fill"
            )
        ]
    }

    private static func item(
        id: String,
        name: String,
        note: String,
        path: String,
        category: CleanCategory,
        safety: Safety,
        size: Int64,
        modified: Date?,
        symbol: String,
        action: CleanAction? = nil
    ) -> CleanItem {
        CleanItem(
            id: id,
            name: name,
            path: path,
            note: note,
            category: category,
            safety: safety,
            size: size,
            modified: modified,
            symbol: symbol,
            action: action ?? .trash([Paths.expand(path)])
        )
    }
}
