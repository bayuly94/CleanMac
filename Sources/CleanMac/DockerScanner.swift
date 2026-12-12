import Foundation

enum DockerScanner {
    /// Locates the docker CLI in the usual places, falling back to the login shell PATH.
    static func dockerExecutable(controller: ScanController? = nil) -> String? {
        let fm = FileManager.default
        let candidates = [
            "/usr/local/bin/docker",
            "/opt/homebrew/bin/docker",
            Paths.inHome(".docker/bin/docker").path
        ]
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        let result = Shell.run("/bin/zsh", ["-lc", "command -v docker"], timeout: 8, controller: controller)
        let line = result.stdout
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last ?? ""
        return line.isEmpty ? nil : line
    }

    static func scan(controller: ScanController? = nil) -> [CleanItem] {
        guard let docker = dockerExecutable(controller: controller) else { return [] }

        let info = Shell.run(
            docker, ["info", "--format", "{{.ServerVersion}}"],
            timeout: 10, controller: controller
        )
        guard info.succeeded else { return [] }

        let df = Shell.run(
            docker, ["system", "df", "--format", "{{json .}}"],
            timeout: 15, controller: controller
        )
        guard df.succeeded else { return [] }

        var items: [CleanItem] = []

        for object in jsonLines(df.stdout) {
            let type = (string(object["Type"]) ?? "").lowercased()
            let total = int(object["TotalCount"]) ?? 0
            let active = int(object["Active"]) ?? 0
            let reclaimable = parseDockerSize(string(object["Reclaimable"]) ?? "")
            let idle = max(0, total - active)

            guard reclaimable > 0 || idle > 0 else { continue }

            if type.contains("container") {
                items.append(CleanItem(
                    id: "docker-container-prune",
                    name: "Container berhenti",
                    path: "docker container prune",
                    note: "\(idle) dari \(total) container tidak berjalan",
                    category: .docker,
                    safety: .safe,
                    size: reclaimable,
                    modified: nil,
                    symbol: "shippingbox.fill",
                    action: .docker(executable: docker, arguments: ["container", "prune", "-f"])
                ))
            } else if type.contains("image") {
                items.append(CleanItem(
                    id: "docker-image-prune",
                    name: "Image tidak terpakai",
                    path: "docker image prune -a",
                    note: "\(idle) dari \(total) image tidak dipakai container",
                    category: .docker,
                    safety: .caution,
                    size: reclaimable,
                    modified: nil,
                    symbol: "photo.stack.fill",
                    action: .docker(executable: docker, arguments: ["image", "prune", "-a", "-f"])
                ))
            } else if type.contains("volume") {
                items.append(CleanItem(
                    id: "docker-volume-prune",
                    name: "Volume Docker tidak terpakai",
                    path: "docker volume prune",
                    note: "\(idle) volume • data di dalamnya hilang permanen",
                    category: .docker,
                    safety: .caution,
                    size: reclaimable,
                    modified: nil,
                    symbol: "externaldrive.fill",
                    action: .docker(executable: docker, arguments: ["volume", "prune", "-f"])
                ))
            } else if type.contains("cache") {
                items.append(CleanItem(
                    id: "docker-build-cache",
                    name: "Build cache Docker",
                    path: "docker builder prune",
                    note: "Layer cache • dibuat ulang saat build berikutnya",
                    category: .docker,
                    safety: .safe,
                    size: reclaimable,
                    modified: nil,
                    symbol: "square.3.layers.3d",
                    action: .docker(executable: docker, arguments: ["builder", "prune", "-f"])
                ))
            }
        }
        return items
    }

    // MARK: - Helpers

    private static func jsonLines(_ output: String) -> [[String: Any]] {
        output.split(separator: "\n").compactMap { line in
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return nil }
            return object
        }
    }

    private static func string(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    private static func int(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    /// Parses Docker's human sizes such as "1.23GB", "512MB (5%)", "0B".
    static func parseDockerSize(_ text: String) -> Int64 {
        let token = text
            .split(separator: " ")
            .first
            .map(String.init) ?? ""
        guard let match = token.range(of: "^[0-9]+(\\.[0-9]+)?", options: .regularExpression) else { return 0 }
        let number = Double(token[match]) ?? 0
        let unit = token[match.upperBound...].uppercased()

        let multiplier: Double
        switch unit {
        case "TB": multiplier = 1_000_000_000_000
        case "GB": multiplier = 1_000_000_000
        case "MB": multiplier = 1_000_000
        case "KB": multiplier = 1_000
        default: multiplier = 1
        }
        return Int64(number * multiplier)
    }
}
