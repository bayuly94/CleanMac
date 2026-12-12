import SwiftUI

enum CleanCategory: String, CaseIterable, Identifiable, Sendable {
    case projectArtifacts, xcode, packageCaches, appCaches, docker, largeFiles, trash

    var id: String { rawValue }

    var title: String {
        switch self {
        case .projectArtifacts: return "Artefak Proyek"
        case .xcode: return "Xcode & Simulator"
        case .packageCaches: return "Cache Package"
        case .appCaches: return "Cache Aplikasi"
        case .docker: return "Docker"
        case .largeFiles: return "File Besar & Lama"
        case .trash: return "Trash"
        }
    }

    var blurb: String {
        switch self {
        case .projectArtifacts: return "node_modules, build, .dart_tool, target, Pods"
        case .xcode: return "DerivedData, Archives, device support, simulator"
        case .packageCaches: return "npm, pub, gradle, cocoapods, swiftpm, homebrew"
        case .appCaches: return "Cache aplikasi & log yang menumpuk"
        case .docker: return "Container berhenti, image, build cache, volume"
        case .largeFiles: return "File besar yang sudah lama tidak dibuka"
        case .trash: return "Item yang sudah ada di Trash"
        }
    }

    var symbol: String {
        switch self {
        case .projectArtifacts: return "shippingbox.fill"
        case .xcode: return "hammer.fill"
        case .packageCaches: return "archivebox.fill"
        case .appCaches: return "square.stack.3d.up.fill"
        case .docker: return "shippingbox.and.arrow.backward.fill"
        case .largeFiles: return "doc.fill"
        case .trash: return "trash.fill"
        }
    }

    var tint: Color {
        switch self {
        case .projectArtifacts: return .indigo
        case .xcode: return .blue
        case .packageCaches: return .teal
        case .appCaches: return .purple
        case .docker: return .cyan
        case .largeFiles: return .orange
        case .trash: return .gray
        }
    }
}

enum Safety: String, Sendable {
    case safe
    case caution

    var label: String { self == .safe ? "Aman" : "Periksa" }
    var color: Color { self == .safe ? .green : .orange }
}

enum SortMode: String, CaseIterable, Identifiable, Sendable {
    case sizeDesc
    case sizeAsc
    case nameAsc
    case nameDesc
    case modifiedDesc
    case modifiedAsc

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sizeDesc: return "Ukuran: terbesar"
        case .sizeAsc: return "Ukuran: terkecil"
        case .nameAsc: return "Nama: A–Z"
        case .nameDesc: return "Nama: Z–A"
        case .modifiedDesc: return "Terbaru diubah"
        case .modifiedAsc: return "Terlama diubah"
        }
    }

    var symbol: String {
        switch self {
        case .sizeDesc: return "arrow.down"
        case .sizeAsc: return "arrow.up"
        case .nameAsc: return "arrow.up"
        case .nameDesc: return "arrow.down"
        case .modifiedDesc: return "arrow.down"
        case .modifiedAsc: return "arrow.up"
        }
    }

    var isDescending: Bool {
        switch self {
        case .sizeDesc, .nameDesc, .modifiedDesc: return true
        case .sizeAsc, .nameAsc, .modifiedAsc: return false
        }
    }
}

enum CleanAction: Sendable {
    case trash([URL])
    case delete([URL])
    case emptyTrash
    case docker(executable: String, arguments: [String])
    case simulatorCleanup
}

struct CleanItem: Identifiable, Sendable {
    let id: String
    let name: String
    let path: String
    let note: String
    let category: CleanCategory
    let safety: Safety
    let size: Int64
    let modified: Date?
    let symbol: String
    let action: CleanAction

    var sizeText: String { size > 0 ? ByteCount.format(size) : "—" }
}

struct CleanFailure: Identifiable, Sendable {
    let id: String
    let name: String
    let message: String
}

struct CleanReport: Sendable {
    var freed: Int64 = 0
    var removedIDs: Set<String> = []
    var failures: [CleanFailure] = []

    var itemCount: Int { removedIDs.count }
    var freedText: String { ByteCount.format(freed) }
    var hasFailures: Bool { !failures.isEmpty }
}

struct ScanUpdate: Sendable {
    var status: String?
    var fraction: Double?
    var items: [CleanItem] = []
    var finished: Bool = false
}
