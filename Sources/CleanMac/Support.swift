import Foundation

enum ByteCount {
    static func format(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 B" }
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        formatter.isAdaptive = true
        return formatter.string(fromByteCount: bytes)
    }
}

enum Paths {
    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }

    static func expand(_ string: String) -> URL {
        URL(fileURLWithPath: (string as NSString).expandingTildeInPath, isDirectory: true)
    }

    static func inHome(_ relative: String) -> URL {
        home.appendingPathComponent(relative)
    }

    static func abbreviate(_ path: String) -> String {
        let homePath = home.path
        if path == homePath { return "~" }
        if path.hasPrefix(homePath + "/") {
            return "~" + String(path.dropFirst(homePath.count))
        }
        return path
    }

    static func abbreviate(_ url: URL) -> String {
        abbreviate(url.path)
    }

    static func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}

struct DiskInfo: Sendable {
    var total: Int64 = 0
    var free: Int64 = 0

    var used: Int64 { max(0, total - free) }
    var usedFraction: Double { total > 0 ? Double(used) / Double(total) : 0 }
    var freeText: String { ByteCount.format(free) }
    var totalText: String { ByteCount.format(total) }

    static func load() -> DiskInfo {
        let url = URL(fileURLWithPath: "/")
        var info = DiskInfo()
        if let values = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
            if let total = values.volumeTotalCapacity { info.total = Int64(total) }
            if let free = values.volumeAvailableCapacityForImportantUsage { info.free = free }
        }
        return info
    }
}

struct CommandResult: Sendable {
    var status: Int32
    var stdout: String
    var stderr: String
    var succeeded: Bool { status == 0 }
}

enum Shell {
    static func run(_ executable: String,
                    _ arguments: [String],
                    timeout: TimeInterval = 120,
                    environment: [String: String] = [:]) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment.forEach { env[$0.key] = $0.value }
        process.environment = env

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return CommandResult(status: -1, stdout: "", stderr: error.localizedDescription)
        }

        let watchdog = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()

        return CommandResult(
            status: process.terminationStatus,
            stdout: String(data: outData, encoding: .utf8) ?? "",
            stderr: String(data: errData, encoding: .utf8) ?? ""
        )
    }
}

enum DiskSize {
    static func bytes(at url: URL) -> Int64 {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }

        if !isDirectory.boolValue {
            let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey])
            return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? values?.fileSize ?? 0)
        }

        let result = Shell.run("/usr/bin/du", ["-skx", url.path], timeout: 180)
        guard let line = result.stdout.split(separator: "\n").first else { return 0 }
        let kb = line.split(separator: "\t").first
            .flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) } ?? 0
        return kb * 1024
    }

    /// Sizes of direct children using a single `du -d 1` pass (fast for big cache folders).
    static func childSizes(of directory: URL) -> [(url: URL, size: Int64)] {
        guard Paths.exists(directory) else { return [] }
        let result = Shell.run("/usr/bin/du", ["-skx", "-d", "1", directory.path], timeout: 180)
        guard result.succeeded || !result.stdout.isEmpty else { return [] }

        var entries: [(URL, Int64)] = []
        for line in result.stdout.split(separator: "\n") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            guard let kb = Int64(parts[0].trimmingCharacters(in: .whitespaces)) else { continue }
            let path = String(parts[1])
            if path == directory.path { continue }
            entries.append((URL(fileURLWithPath: path), kb * 1024))
        }
        return entries
    }
}

enum DateText {
    static func relative(_ date: Date?) -> String? {
        guard let date else { return nil }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        formatter.locale = Locale(identifier: "id_ID")
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    static func short(_ date: Date?) -> String? {
        guard let date else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "id_ID")
        formatter.dateFormat = "d MMM yyyy"
        return formatter.string(from: date)
    }
}
