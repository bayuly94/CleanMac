import Foundation
import Darwin

enum ByteCount {
    // Creating formatters per row was a measurable cost while scrolling.
    // ByteCountFormatter is not thread-safe, so calls are serialized.
    private static let lock = NSLock()
    private static let formatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowsNonnumericFormatting = false
        formatter.isAdaptive = true
        return formatter
    }()

    static func format(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 B" }
        lock.lock()
        defer { lock.unlock() }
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

struct DiskInfo: Sendable, Codable {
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

/// Tracks child processes of one scan so a cancelled scan can stop its `du`/`find` work
/// instead of waiting for every command to finish on its own.
final class ScanController: @unchecked Sendable {
    private let lock = NSLock()
    private var processes: [Process] = []
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func track(_ process: Process) {
        lock.lock()
        if cancelled {
            lock.unlock()
            process.terminate()
            return
        }
        processes.append(process)
        lock.unlock()
    }

    func untrack(_ process: Process) {
        lock.lock()
        processes.removeAll { $0 === process }
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let running = processes
        processes.removeAll()
        lock.unlock()

        for process in running where process.isRunning {
            process.terminate()
        }
    }
}

/// Combines the progress of concurrent scan stages into one monotonic fraction.
actor ScanProgress {
    private var values: [String: Double] = [:]
    private let weights: [String: Double]

    init(weights: [String: Double]) {
        self.weights = weights
    }

    func update(_ stage: String, _ value: Double) -> Double {
        values[stage] = min(max(value, 0), 1)
        var total = 0.0
        for (stage, weight) in weights {
            total += weight * (values[stage] ?? 0)
        }
        return min(max(total, 0), 1)
    }
}

enum Shell {
    static func run(_ executable: String,
                    _ arguments: [String],
                    timeout: TimeInterval = 120,
                    environment: [String: String] = [:],
                    controller: ScanController? = nil) -> CommandResult {
        if controller?.isCancelled == true {
            return CommandResult(status: -1, stdout: "", stderr: "Dibatalkan")
        }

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

        controller?.track(process)
        defer { controller?.untrack(process) }

        // Escalate to SIGKILL when a child ignores SIGTERM.
        let watchdog = DispatchWorkItem {
            guard process.isRunning else { return }
            process.terminate()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout, execute: watchdog)

        // Drain stdout and stderr with one non-blocking poll loop. Reading one
        // pipe to EOF first deadlocks when the child fills the other pipe, and
        // spawning reader threads starves the Swift concurrency pool when many
        // scans run at once.
        let outFD = outPipe.fileHandleForReading.fileDescriptor
        let errFD = errPipe.fileHandleForReading.fileDescriptor
        var outData = Data()
        var errData = Data()
        var openFDs = [outFD, errFD]

        for fd in openFDs {
            let flags = fcntl(fd, F_GETFL)
            if flags >= 0 {
                _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
            }
        }

        func drain(_ fd: Int32) -> Bool {
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while true {
                let count = read(fd, &buffer, buffer.count)
                if count > 0 {
                    if fd == outFD {
                        outData.append(buffer, count: count)
                    } else {
                        errData.append(buffer, count: count)
                    }
                } else if count == 0 {
                    return false
                } else if errno == EINTR {
                    continue
                } else {
                    return errno == EAGAIN || errno == EWOULDBLOCK
                }
            }
        }

        while !openFDs.isEmpty {
            var descriptors = openFDs.map {
                pollfd(fd: $0, events: Int16(POLLIN), revents: 0)
            }
            let ready = poll(&descriptors, nfds_t(descriptors.count), 200)

            if ready > 0 {
                for descriptor in descriptors where descriptor.revents != 0 {
                    if !drain(descriptor.fd) {
                        openFDs.removeAll { $0 == descriptor.fd }
                    }
                }
            }

            // Once the child is gone, take whatever is buffered and stop. A
            // helper process may still hold the pipe open, which must not hang
            // the scan.
            if !process.isRunning {
                for fd in openFDs where !drain(fd) {
                    openFDs.removeAll { $0 == fd }
                }
                break
            }
        }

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
    static func bytes(at url: URL, controller: ScanController? = nil) -> Int64 {
        let fm = FileManager.default
        var isDirectory: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return 0 }

        if !isDirectory.boolValue {
            let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey])
            return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? values?.fileSize ?? 0)
        }

        let result = Shell.run("/usr/bin/du", ["-skx", url.path], timeout: 180, controller: controller)
        guard let line = result.stdout.split(separator: "\n").first else { return 0 }
        let kb = line.split(separator: "\t").first
            .flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) } ?? 0
        return kb * 1024
    }

    /// Sizes of direct children using a single `du -d 1` pass (fast for big cache folders).
    static func childSizes(of directory: URL, controller: ScanController? = nil) -> [(url: URL, size: Int64)] {
        guard Paths.exists(directory) else { return [] }
        let result = Shell.run("/usr/bin/du", ["-skx", "-d", "1", directory.path], timeout: 180, controller: controller)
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
    private static let locale = Locale(identifier: "id_ID")

    // FormatStyle values are thread-safe, unlike shared DateFormatter instances.
    static func relative(_ date: Date?) -> String? {
        guard let date else { return nil }
        return date.formatted(Date.RelativeFormatStyle(
            presentation: .named,
            unitsStyle: .abbreviated,
            locale: locale
        ))
    }

    static func short(_ date: Date?) -> String? {
        guard let date else { return nil }
        return date.formatted(Date.FormatStyle(
            date: .abbreviated,
            time: .omitted,
            locale: locale
        ))
    }
}
