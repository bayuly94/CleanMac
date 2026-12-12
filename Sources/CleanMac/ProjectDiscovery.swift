import Foundation

struct Candidate: Sendable {
    let url: URL
    let name: String
    let note: String
    let category: CleanCategory
    let safety: Safety
    let symbol: String
    var modified: Date?

    func item(size: Int64) -> CleanItem {
        CleanItem(
            id: "trash:\(url.path)",
            name: name,
            path: Paths.abbreviate(url),
            note: note,
            category: category,
            safety: safety,
            size: size,
            modified: modified,
            symbol: symbol,
            action: .trash([url])
        )
    }
}

enum ProjectDiscovery {
    /// Walks the given roots and finds regenerable build artifacts inside projects.
    static func artifacts(roots: [URL], depth: Int) -> [Candidate] {
        let fm = FileManager.default
        var results: [Candidate] = []
        var seen = Set<String>()

        for root in roots {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: root.path, isDirectory: &isDirectory), isDirectory.boolValue else { continue }
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
                options: [],
                errorHandler: { _, _ in true }
            ) else { continue }

            while let url = enumerator.nextObject() as? URL {
                guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey]),
                      values.isDirectory == true else { continue }

                let relativeDepth = url.pathComponents.count - root.pathComponents.count
                if relativeDepth > depth {
                    enumerator.skipDescendants()
                    continue
                }

                if let candidate = match(url) {
                    if seen.insert(candidate.url.path).inserted {
                        results.append(candidate)
                    }
                    enumerator.skipDescendants()
                    continue
                }

                let name = url.lastPathComponent
                if [".git", "Library", ".Trash", "DerivedData", ".gradle", ".pub-cache", ".cache", "vendor"].contains(name) {
                    enumerator.skipDescendants()
                }
            }
        }
        return results
    }

    private static func match(_ url: URL) -> Candidate? {
        let name = url.lastPathComponent
        let parent = url.deletingLastPathComponent()
        let projectName = parent.lastPathComponent

        func sibling(_ file: String) -> Bool {
            FileManager.default.fileExists(atPath: parent.appendingPathComponent(file).path)
        }
        func inside(_ path: String) -> Bool {
            FileManager.default.fileExists(atPath: url.appendingPathComponent(path).path)
        }

        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate

        switch name {
        case "node_modules":
            return Candidate(
                url: url, name: projectName, note: "node_modules",
                category: .projectArtifacts, safety: .safe,
                symbol: "shippingbox.fill", modified: modified
            )

        case ".dart_tool" where sibling("pubspec.yaml"):
            return Candidate(
                url: url, name: projectName, note: ".dart_tool",
                category: .projectArtifacts, safety: .safe,
                symbol: "bird.fill", modified: modified
            )

        case "build" where sibling("pubspec.yaml") && (inside("flutter_assets") || inside("ios") || inside("app") || inside("web")):
            return Candidate(
                url: url, name: projectName, note: "Flutter build",
                category: .projectArtifacts, safety: .safe,
                symbol: "hammer.fill", modified: modified
            )

        case ".next" where sibling("next.config.js") || sibling("next.config.mjs") || sibling("next.config.ts"):
            return Candidate(
                url: url, name: projectName, note: ".next",
                category: .projectArtifacts, safety: .safe,
                symbol: "chevron.left.forwardslash.chevron.right", modified: modified
            )

        case "target" where sibling("Cargo.toml"):
            return Candidate(
                url: url, name: projectName, note: "Rust target",
                category: .projectArtifacts, safety: .safe,
                symbol: "gearshape.2.fill", modified: modified
            )

        case ".build" where sibling("Package.swift"):
            return Candidate(
                url: url, name: projectName, note: "SwiftPM build",
                category: .projectArtifacts, safety: .safe,
                symbol: "swift", modified: modified
            )

        case "Pods" where sibling("Podfile"):
            return Candidate(
                url: url, name: projectName, note: "CocoaPods",
                category: .projectArtifacts, safety: .safe,
                symbol: "square.stack.3d.up.fill", modified: modified
            )

        case "vendor" where sibling("composer.json"):
            return Candidate(
                url: url, name: projectName, note: "Composer vendor",
                category: .projectArtifacts, safety: .safe,
                symbol: "shippingbox.fill", modified: modified
            )

        case ".venv", "venv":
            guard sibling("pyproject.toml") || sibling("requirements.txt") else { return nil }
            return Candidate(
                url: url, name: projectName, note: "Python venv",
                category: .projectArtifacts, safety: .caution,
                symbol: "terminal.fill", modified: modified
            )

        default:
            return nil
        }
    }
}
