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
                Text("Lara app data")
            } footer: {
                Text("Estimates use allocated file sizes. A + means some files could not be read. The app bundle and iPadOS or iOS System Data are excluded.")
            }
            Section("Session log") {
                Text("Lara starts a new log at launch and restarts the file when the next entry would exceed 4 MiB. Use the trash button in Logs to clear it sooner.")
            }
        }
        .navigationTitle("Lara Storage")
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

#if compiler(>=6.2)
nonisolated
#endif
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
