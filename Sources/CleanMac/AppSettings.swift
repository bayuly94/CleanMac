import Foundation

final class AppSettings: ObservableObject {
    @Published var scanOnLaunch: Bool { didSet { persist() } }
    @Published var autoSelectSafe: Bool { didSet { persist() } }
    @Published var permanentDelete: Bool { didSet { persist() } }
    @Published var includeDocker: Bool { didSet { persist() } }
    @Published var includeLargeFiles: Bool { didSet { persist() } }
    @Published var scanDepth: Int { didSet { persist() } }
    @Published var projectRoots: [String] { didSet { persist() } }
    @Published var sortMode: SortMode { didSet { persist() } }

    private let defaults = UserDefaults.standard

    init() {
        defaults.register(defaults: [
            "scanOnLaunch": true,
            "autoSelectSafe": true,
            "permanentDelete": false,
            "includeDocker": true,
            "includeLargeFiles": true,
            "scanDepth": 5,
            "sortMode": "sizeDesc"
        ])

        scanOnLaunch = defaults.bool(forKey: "scanOnLaunch")
        autoSelectSafe = defaults.bool(forKey: "autoSelectSafe")
        permanentDelete = defaults.bool(forKey: "permanentDelete")
        includeDocker = defaults.bool(forKey: "includeDocker")
        includeLargeFiles = defaults.bool(forKey: "includeLargeFiles")
        scanDepth = defaults.integer(forKey: "scanDepth")
        sortMode = SortMode(rawValue: defaults.string(forKey: "sortMode") ?? "") ?? .sizeDesc

        if let saved = defaults.stringArray(forKey: "projectRoots"), !saved.isEmpty {
            projectRoots = saved
        } else {
            projectRoots = Self.defaultRoots()
        }
    }

    var rootURLs: [URL] {
        projectRoots.map { Paths.expand($0) }.filter { Paths.exists($0) }
    }

    func addRoot(_ url: URL) {
        let value = Paths.abbreviate(url)
        guard !projectRoots.contains(value) else { return }
        projectRoots.append(value)
    }

    func removeRoot(_ root: String) {
        projectRoots.removeAll { $0 == root }
    }

    func resetRoots() {
        projectRoots = Self.defaultRoots()
    }

    private func persist() {
        defaults.set(scanOnLaunch, forKey: "scanOnLaunch")
        defaults.set(autoSelectSafe, forKey: "autoSelectSafe")
        defaults.set(permanentDelete, forKey: "permanentDelete")
        defaults.set(includeDocker, forKey: "includeDocker")
        defaults.set(includeLargeFiles, forKey: "includeLargeFiles")
        defaults.set(scanDepth, forKey: "scanDepth")
        defaults.set(projectRoots, forKey: "projectRoots")
        defaults.set(sortMode.rawValue, forKey: "sortMode")
    }

    static func defaultRoots() -> [String] {
        ["~/projects", "~/Developer", "~/Documents/Projects"]
            .filter { FileManager.default.fileExists(atPath: (($0 as NSString).expandingTildeInPath)) }
    }
}
