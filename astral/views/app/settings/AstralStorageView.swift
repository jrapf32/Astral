import SwiftUI
import Foundation

struct LaraStorageView: View {
    @State private var rows: [StorageRow] = []
    @State private var revision = 0
    @State private var scanning = false

    var body: some View {
        List {
            Section {
                ForEach(rows) { row in
                    LabeledContent(row.name, value: row.formatted)
                }
                if scanning { ProgressView("Counting app files…") }
                Button("Refresh") { revision += 1 }.disabled(scanning)
            } header: {
                Text("Astral app data")
            } footer: {
                Text("Estimates use allocated file sizes. A + means some files could not be read. The app bundle and iPadOS or iOS System Data are excluded.")
            }
            Section("Session log") {
                Text("Astral starts a new log at launch and restarts the file when the next entry would exceed 4 MiB. Use the trash button in Logs to clear it sooner.")
            }
        }
        .astralSurface()
        .navigationTitle("Astral Storage")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: revision) {
            scanning = true
            let job = Task.detached(priority: .utility) { StorageRow.scan() }
            let result = await withTaskCancellationHandler {
                await job.value
            } onCancel: {
                job.cancel()
            }
            guard !Task.isCancelled else { return }
            rows = result
            scanning = false
        }
    }
}

private struct StorageRow: Identifiable, Sendable {
    let name: String
    var id: String { name }
    var bytes: Int64 = 0
    var partial = false
    var formatted: String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) + (partial ? "+" : "")
    }

    static func scan() -> [StorageRow] {
        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first
        let library = fm.urls(for: .libraryDirectory, in: .userDomainMask).first
        let roots: [(String, URL?)] = [
            ("Other documents", docs), ("Library", library), ("Temporary files", fm.temporaryDirectory)
        ]
        var result = [StorageRow(name: "Session log"), StorageRow(name: "Caches")]
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey,
                                         .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        for (index, root) in roots.enumerated() {
            var row = StorageRow(name: root.0)
            var incomplete = false
            guard let base = root.1, let files = fm.enumerator(
                at: base, includingPropertiesForKeys: Array(keys), options: [],
                errorHandler: { _, _ in incomplete = true
                    return true }
            ) else {
                row.partial = true
                result.append(row)
                continue
            }
            let depth = base.pathComponents.count
            for case let file as URL in files {
                if Task.isCancelled { return [] }
                do {
                    let values = try file.resourceValues(forKeys: keys)
                    if values.isSymbolicLink == true { files.skipDescendants()
                        continue }
                    guard values.isRegularFile == true else { continue }
                    guard let size = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? values.fileSize else {
                        incomplete = true
                        continue
                    }
                    let path = file.pathComponents.dropFirst(depth)
                    if index == 0 && path.count == 1 && path.first == "lara.log" {
                        result[0].bytes += Int64(size)
                    } else if index == 1 && path.first == "Caches" {
                        result[1].bytes += Int64(size)
                    } else {
                        row.bytes += Int64(size)
                    }
                } catch { incomplete = true }
            }
            row.partial = incomplete
            if incomplete && index < 2 { result[index].partial = true }
            result.append(row)
        }
        return result
    }
}

struct AstralStorageBreakdown: View {
    @State private var rows: [StorageRow] = []
    @AppStorage("astral.accent") private var accent = "Violet"

    private var total: Int64 { rows.reduce(Int64(0)) { $0 + $1.bytes } }

    private func color(_ row: StorageRow) -> Color {
        switch row.name {
        case "Session log": return .pink
        case "Caches": return .orange
        case "Other documents": return .blue
        case "Library": return .mint
        default: return .purple
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if rows.isEmpty {
                ProgressView("Counting app data…")
            } else {
                Text(ByteCountFormatter.string(fromByteCount: total, countStyle: .file)
                     + (rows.contains(where: { $0.partial }) ? "+" : ""))
                    .font(.title2.bold().monospacedDigit())
                if total > 0 {
                    GeometryReader { proxy in
                        HStack(spacing: 0) {
                            ForEach(rows) { row in
                                Rectangle().fill(color(row))
                                    .frame(width: max(0, proxy.size.width) * CGFloat(row.bytes) / CGFloat(total))
                            }
                        }
                        .clipShape(Capsule())
                    }
                    .frame(height: 9)
                    .accessibilityHidden(true)
                }
                ForEach(rows) { row in
                    HStack(spacing: 8) {
                        Circle().fill(color(row)).frame(width: 9, height: 9)
                        LabeledContent(row.name, value: row.formatted)
                    }
                }
                Text("Estimated space used by Astral’s files. A + indicates a partial count.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline.monospacedDigit())
        .padding(.vertical, 8)
        .tint(AstralPalette.color(accent))
        .task {
            let job = Task.detached(priority: .utility) { StorageRow.scan() }
            let snapshot = await withTaskCancellationHandler {
                await job.value
            } onCancel: {
                job.cancel()
            }
            if !Task.isCancelled { rows = snapshot }
        }
    }
}
