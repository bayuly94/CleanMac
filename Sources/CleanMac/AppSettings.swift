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
            // Selecting every "safe" item on first launch could pick tens of GB
            // before the user has looked at the list, so this is opt-in now.
            "autoSelectSafe": false,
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

    @discardableResult
    func addRoot(_ url: URL) -> Bool {
        guard Self.isAcceptableRoot(url) else { return false }
        let value = Paths.abbreviate(url)
        guard !projectRoots.contains(value) else { return true }
        projectRoots.append(value)
        return true
    }

    /// Rejects roots that would be too broad to be safe (home, `/`, `/Volumes`, ...).
    static func isAcceptableRoot(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        let denied = [
            "/", "/Users", "/Volumes", "/System", "/Library", "/Applications",
            "/private", "/tmp", "/opt", "/usr", "/bin", "/sbin", "/etc", "/var",
            Paths.home.path
        ]
        guard !denied.contains(path) else { return false }
        return path.split(separator: "/").count >= 2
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
