import SwiftUI

struct ReportBanner: View {
    @EnvironmentObject private var state: AppState
    let report: CleanReport

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: report.hasFailures ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(report.hasFailures ? Color.orange : Color.green)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                Text(summary)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)

                if report.hasFailures {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(report.failures.prefix(3)) { failure in
                            Text("• \(failure.name): \(failure.message)")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                }
            }

            Spacer()

            if report.usedTrash {
                Button("Kosongkan Trash") { state.emptyTrashNow() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(state.cleaning)
                    .help("Hapus permanen item yang baru dipindahkan ke Trash")
            }

            Button { state.lastReport = nil } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tertiary)
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill((report.hasFailures ? Color.orange : Color.green).opacity(0.08))
        )
    }

    private var title: String {
        if report.hasFailures { return "Selesai dengan catatan" }
        if report.usedTrash && report.freed == 0 { return "Item dipindahkan ke Trash" }
        return "Pembersihan selesai"
    }

    private var summary: String {
        var parts: [String] = []
        if report.trashedCount > 0 {
            parts.append("\(report.trashedCount) item • \(report.trashedText) dipindahkan ke Trash")
        }
        if report.freed > 0 {
            parts.append("\(report.freedText) dibebaskan")
        }
        if parts.isEmpty {
            parts.append("\(report.itemCount) item dibersihkan")
        }

        var text = parts.joined(separator: " • ")
        if report.usedTrash {
            text += " • Kosongkan Trash untuk membebaskan ruang"
        }
        if report.hasFailures {
            text += " • \(report.failures.count) gagal"
        }
        return text
    }
}

struct CleaningOverlay: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        ZStack {
            Color.black.opacity(0.18).ignoresSafeArea()

            VStack(spacing: 12) {
                ProgressView().controlSize(.large)
                Text("Membersihkan…")
                    .font(.system(size: 13, weight: .semibold))
                Text(state.cleanStatus)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
            .padding(24)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(radius: 20)
        }
        .transition(.opacity)
    }
}

struct ConfirmSheet: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    Circle().fill(Color.red.opacity(0.12)).frame(width: 40, height: 40)
                    Image(systemName: "trash").foregroundStyle(.red)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("Bersihkan \(state.selectedItems.count) item?")
                        .font(.system(size: 16, weight: .bold))
                    Text(settings.permanentDelete
                         ? "Item akan dihapus permanen. Tindakan ini tidak bisa dibatalkan."
                         : "Item dipindahkan ke Trash, jadi masih bisa dipulihkan. Ruang disk baru bebas setelah Trash dikosongkan.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(groups, id: \.0) { group in
                        HStack(spacing: 8) {
                            Image(systemName: group.0.symbol)
                                .foregroundStyle(group.0.tint)
                                .frame(width: 18)
                            Text(group.0.title)
                                .font(.system(size: 11, weight: .medium))
                            Text("\(group.1.count) item")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(ByteCount.format(group.1.reduce(0) { $0 + $1.size }))
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)

                        // Show what is actually going so the confirmation has names,
                        // not only category totals.
                        ForEach(group.1.prefix(3)) { item in
                            HStack(spacing: 8) {
                                Text(item.name)
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Text(item.sizeText)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.leading, 26)
                            .padding(.bottom, 2)
                        }
                        if group.1.count > 3 {
                            Text("dan \(group.1.count - 3) item lainnya")
                                .font(.system(size: 9.5))
                                .foregroundStyle(.tertiary)
                                .padding(.leading, 26)
                                .padding(.bottom, 2)
                        }

                        Divider()
                    }
                }
            }
            .frame(maxHeight: 260)

            if state.selectedCautionCount > 0 {
                Label("\(state.selectedCautionCount) item ditandai \"Periksa\". Pastikan kamu tidak membutuhkannya.",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.orange)
            }

            if hasDockerAction {
                Label("Perintah Docker akan dijalankan dan tidak bisa dibatalkan.",
                      systemImage: "shippingbox.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 10) {
                Text(ByteCount.format(state.selectedSize))
                    .font(.system(size: 13, weight: .semibold))
                Text(settings.permanentDelete ? "akan dihapus permanen" : "akan dipindahkan ke Trash")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)

                Spacer()

                Button("Batal") { state.showConfirm = false }
                    .keyboardShortcut(.cancelAction)

                Button(action: state.cleanSelected) {
                    Text(settings.permanentDelete ? "Hapus Permanen" : "Pindahkan ke Trash")
                        .frame(minWidth: 130)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private var groups: [(CleanCategory, [CleanItem])] {
        CleanCategory.allCases.compactMap { category in
            let list = state.selectedItems.filter { $0.category == category }
            return list.isEmpty ? nil : (category, list)
        }
    }

    private var hasDockerAction: Bool {
        state.selectedItems.contains { item in
            if case .docker = item.action { return true }
            return false
        }
    }
}
