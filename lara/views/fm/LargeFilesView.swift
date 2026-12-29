//
//  LargeFilesView.swift
//  lara
//

import SwiftUI
import Combine

struct santanderlargefile: Identifiable, Hashable {
    let path: String
    let size: Int64
    let isdir: Bool

    init(path: String, size: Int64, isdir: Bool = false) {
        self.path = path
        self.size = size
        self.isdir = isdir
    }

    var id: String { path }
    var name: String { (path as NSString).lastPathComponent }
    var directory: String {
        let dir = (path as NSString).deletingLastPathComponent
        return dir.isEmpty ? "/" : dir
    }
    var item: santanderitem { santanderitem(path: path, isdir: isdir) }
    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

enum santanderLargeFileScope: String, CaseIterable, Identifiable {
    case folder = "Current Folder"
    case root = "Entire Device"

    var id: String { rawValue }
}

enum santanderLargeItemKind: String, CaseIterable, Identifiable {
    case files = "Files"
    case folders = "Folders"
    case both = "Files & Folders"

    var id: String { rawValue }
}

enum santanderLargeFileThreshold: Int64, CaseIterable, Identifiable {
    case mb50 = 50_000_000
    case mb100 = 100_000_000
    case mb250 = 250_000_000
    case mb500 = 500_000_000
    case gb1 = 1_000_000_000
    case gb5 = 5_000_000_000

    var id: Int64 { rawValue }
    var label: String {
        ByteCountFormatter.string(fromByteCount: rawValue, countStyle: .file)
    }
}

struct santanderlargefilescan {
    let files: [santanderlargefile]
    let scanned: Int
    let skipped: Int
}

final class santanderlargefilemodel: ObservableObject {
    @Published var results: [santanderlargefile] = []
    @Published var totalBytes: Int64 = 0
    @Published var scanning = false
    @Published var scanned = 0
    @Published var skipped = 0
    @Published var current = ""
    @Published var scanRoot = ""

    private let stateLock = NSLock()
    private var scanToken = 0
    private var cancelled = false

    func cancel() {
        stateLock.lock()
        cancelled = true
        stateLock.unlock()
    }

    func scan(root: String, minSize: Int64, includeHidden: Bool, readsbx: Bool, kind: santanderLargeItemKind) {
        let token: Int
        stateLock.lock()
        scanToken += 1
        token = scanToken
        cancelled = false
        stateLock.unlock()

        DispatchQueue.main.async {
            self.results = []
            self.totalBytes = 0
            self.scanned = 0
            self.skipped = 0
            self.current = root
            self.scanRoot = root
            self.scanning = true
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let outcome = santanderfs.findlargefiles(
                root: root,
                minSize: minSize,
                includeHidden: includeHidden,
                readsbx: readsbx,
                kind: kind,
                isCancelled: { self.iscancelled(token: token) },
                progress: { scanned, skipped, current, files in
                    self.publish(token: token, scanned: scanned, skipped: skipped, current: current, files: files)
                }
            )

            DispatchQueue.main.async {
                self.finish(token: token, outcome: outcome)
            }
        }
    }

    func remove(paths: Set<String>) {
        guard !paths.isEmpty else { return }
        results.removeAll { paths.contains($0.path) }
        totalBytes = results.reduce(0) { $0 + $1.size }
    }

    private func iscancelled(token: Int) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return cancelled || scanToken != token
    }

    private func iscurrent(token: Int) -> Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return scanToken == token
    }

    private func publish(token: Int, scanned: Int, skipped: Int, current: String, files: [santanderlargefile]) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.iscurrent(token: token) else { return }
            self.scanned = scanned
            self.skipped = skipped
            self.current = current
            self.results = files
            self.totalBytes = files.reduce(0) { $0 + $1.size }
        }
    }

    private func finish(token: Int, outcome: santanderlargefilescan) {
        guard iscurrent(token: token) else { return }
        results = outcome.files
        totalBytes = outcome.files.reduce(0) { $0 + $1.size }
        scanned = outcome.scanned
        skipped = outcome.skipped
        current = ""
        scanning = false
    }
}

extension santanderfs {
    static func findlargefiles(
        root: String,
        minSize: Int64,
        includeHidden: Bool,
        readsbx: Bool,
        kind: santanderLargeItemKind,
        isCancelled: () -> Bool,
        progress: (Int, Int, String, [santanderlargefile]) -> Void
    ) -> santanderlargefilescan {
        if readsbx {
            return findlargefilesSBX(
                root: root,
                minSize: minSize,
                includeHidden: includeHidden,
                kind: kind,
                isCancelled: isCancelled,
                progress: progress
            )
        }
        return findlargefilesVFS(
            root: root,
            minSize: minSize,
            includeHidden: includeHidden,
            kind: kind,
            isCancelled: isCancelled,
            progress: progress
        )
    }

    private static func normalizelargescanroot(_ root: String) -> String {
        var out = root
        while out.count > 1 && out.hasSuffix("/") {
            out.removeLast()
        }
        return out.isEmpty ? "/" : out
    }

    private static func largeitems(
        files: [santanderlargefile],
        dirtotals: [String: Int64],
        minSize: Int64,
        kind: santanderLargeItemKind
    ) -> [santanderlargefile] {
        var items: [santanderlargefile] = []
        if kind == .files || kind == .both {
            items.append(contentsOf: files)
        }
        if kind == .folders || kind == .both {
            for (path, size) in dirtotals where size >= minSize {
                items.append(santanderlargefile(path: path, size: size, isdir: true))
            }
        }
        return items.sorted { $0.size > $1.size }
    }

    private static func adddirtotals(path: String, size: Int64, root: String, dirtotals: inout [String: Int64]) {
        var dir = (path as NSString).deletingLastPathComponent
        while !dir.isEmpty && dir != root {
            dirtotals[dir, default: 0] += size
            let parent = (dir as NSString).deletingLastPathComponent
            if parent == dir { break }
            dir = parent
        }
    }

    private static func findlargefilesSBX(
        root: String,
        minSize: Int64,
        includeHidden: Bool,
        kind: santanderLargeItemKind,
        isCancelled: () -> Bool,
        progress: (Int, Int, String, [santanderlargefile]) -> Void
    ) -> santanderlargefilescan {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        var options: FileManager.DirectoryEnumerationOptions = []
        if !includeHidden {
            options.insert(.skipsHiddenFiles)
        }

        let normroot = normalizelargescanroot(root)
        let skipRoots: Set<String> = ["/dev", "/proc", "/System/Volumes/VM"]

        var files: [santanderlargefile] = []
        var dirtotals: [String: Int64] = [:]
        var scanned = 0
        var skipped = 0
        var lastpublish = 0.0

        let en = fm.enumerator(
            at: URL(fileURLWithPath: normroot),
            includingPropertiesForKeys: Array(keys),
            options: options,
            errorHandler: { _, _ in
                skipped += 1
                return true
            }
        )

        if let en {
            for case let url as URL in en {
                if isCancelled() { break }

                let path = url.path
                if skipRoots.contains(path) {
                    en.skipDescendants()
                    continue
                }

                let values = try? url.resourceValues(forKeys: keys)
                if values?.isSymbolicLink == true {
                    if values?.isDirectory == true {
                        en.skipDescendants()
                    }
                    continue
                }
                if values?.isDirectory == true {
                    continue
                }

                var size: Int64?
                if values?.isRegularFile == true {
                    if let fileSize = values?.fileSize {
                        size = Int64(fileSize)
                    }
                } else if let attrs = try? fm.attributesOfItem(atPath: path),
                          (attrs[.type] as? FileAttributeType) == .typeRegular,
                          let number = attrs[.size] as? NSNumber {
                    size = number.int64Value
                }
                guard let size else { continue }

                scanned += 1
                adddirtotals(path: path, size: size, root: normroot, dirtotals: &dirtotals)
                if size >= minSize {
                    files.append(santanderlargefile(path: path, size: size))
                }

                let now = Date().timeIntervalSince1970
                if now - lastpublish >= 0.25 {
                    lastpublish = now
                    let sorted = largeitems(files: files, dirtotals: dirtotals, minSize: minSize, kind: kind)
                    let dir = (path as NSString).deletingLastPathComponent
                    progress(scanned, skipped, dir.isEmpty ? "/" : dir, sorted)
                }
            }
        }

        let sorted = largeitems(files: files, dirtotals: dirtotals, minSize: minSize, kind: kind)
        progress(scanned, skipped, normroot, sorted)
        return santanderlargefilescan(files: sorted, scanned: scanned, skipped: skipped)
    }

    private static func findlargefilesVFS(
        root: String,
        minSize: Int64,
        includeHidden: Bool,
        kind: santanderLargeItemKind,
        isCancelled: () -> Bool,
        progress: (Int, Int, String, [santanderlargefile]) -> Void
    ) -> santanderlargefilescan {
        let mgr = laramgr.shared
        let normroot = normalizelargescanroot(root)
        let skipRoots: Set<String> = ["/dev", "/proc", "/System/Volumes/VM"]

        var stack: [(path: String, depth: Int)] = [(normroot, 0)]
        var visited = Set<String>()
        var files: [santanderlargefile] = []
        var dirtotals: [String: Int64] = [:]
        var scanned = 0
        var skipped = 0
        var lastpublish = 0.0

        while let entry = stack.popLast() {
            if isCancelled() { break }
            if entry.depth > 32 {
                skipped += 1
                continue
            }
            if skipRoots.contains(entry.path) {
                skipped += 1
                continue
            }
            if !visited.insert(entry.path).inserted {
                continue
            }
            guard let entries = mgr.vfslistdir(path: entry.path) else {
                skipped += 1
                continue
            }

            for child in entries {
                if isCancelled() { break }
                if child.name == "." || child.name == ".." { continue }
                if !includeHidden && child.name.hasPrefix(".") { continue }

                let full = entry.path == "/" ? "/" + child.name : entry.path + "/" + child.name
                if child.isDir {
                    stack.append((full, entry.depth + 1))
                    continue
                }

                scanned += 1
                let size = mgr.vfssize(path: full)
                adddirtotals(path: full, size: size, root: normroot, dirtotals: &dirtotals)
                if size >= minSize {
                    files.append(santanderlargefile(path: full, size: size))
                }

                let now = Date().timeIntervalSince1970
                if now - lastpublish >= 0.25 {
                    lastpublish = now
                    let sorted = largeitems(files: files, dirtotals: dirtotals, minSize: minSize, kind: kind)
                    let dir = (full as NSString).deletingLastPathComponent
                    progress(scanned, skipped, dir.isEmpty ? "/" : dir, sorted)
                }
            }
        }

        let sorted = largeitems(files: files, dirtotals: dirtotals, minSize: minSize, kind: kind)
        progress(scanned, skipped, normroot, sorted)
        return santanderlargefilescan(files: sorted, scanned: scanned, skipped: skipped)
    }
}

struct santanderlargefilesview: View {
    let rootPath: String
    let readsbx: Bool
    let onOpen: (santanderitem) -> Void
    let onReveal: (santanderitem) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = santanderlargefilemodel()

    @State private var scope: santanderLargeFileScope = .folder
    @State private var kind: santanderLargeItemKind = .both
    @State private var threshold: santanderLargeFileThreshold = .mb100
    @State private var includeHidden = false

    @State private var selecting = false
    @State private var selectedPaths = Set<String>()
    @State private var pendingDelete: [santanderlargefile] = []
    @State private var infoitem: santanderitem?
    @State private var msg: santandermsg?

    private var scanRoot: String {
        scope == .folder ? rootPath : "/"
    }

    private var selectedFiles: [santanderlargefile] {
        model.results.filter { selectedPaths.contains($0.path) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Location", selection: $scope) {
                        ForEach(santanderLargeFileScope.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }

                    Picker("Show", selection: $kind) {
                        ForEach(santanderLargeItemKind.allCases) { option in
                            Text(option.rawValue).tag(option)
                        }
                    }

                    Picker("Minimum Size", selection: $threshold) {
                        ForEach(santanderLargeFileThreshold.allCases) { option in
                            Text(option.label).tag(option)
                        }
                    }

                    Toggle("Include Hidden Files", isOn: $includeHidden)

                    Text(scanRoot)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } header: {
                    Text("Scan")
                } footer: {
                    if kind != .files || !readsbx {
                        VStack(alignment: .leading, spacing: 4) {
                            if kind != .files {
                                Text("Folder sizes are the sum of scanned file sizes inside them.")
                            }
                            if !readsbx {
                                Text("VFS scans only see entries already present in the namecache, so some folders may be missing or incomplete.")
                            }
                        }
                    }
                }

                Section {
                    HStack(spacing: 12) {
                        if model.scanning {
                            ProgressView()
                        } else {
                            Image(systemName: "checkmark.circle")
                                .foregroundStyle(.green)
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.scanning ? "Scanning..." : "Scan Complete")
                            Text(statusline)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if model.scanning && !model.current.isEmpty {
                                Text(model.current)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }

                        Spacer()

                        if model.scanning {
                            Button("Stop") {
                                model.cancel()
                            }
                            .buttonStyle(.bordered)
                        } else {
                            Button("Scan") {
                                beginScan()
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }

                Section {
                    if model.results.isEmpty {
                        Text(model.scanning
                             ? "Looking for items at least \(threshold.label)..."
                             : (model.scanned == 0
                                ? "No files were scanned."
                                : "No items at least \(threshold.label) were found."))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(model.results) { file in
                            Button {
                                if selecting {
                                    toggleSelection(file)
                                } else {
                                    open(file)
                                }
                            } label: {
                                row(file)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    open(file)
                                } label: {
                                    Label("Open", systemImage: "doc")
                                }

                                Button {
                                    reveal(file)
                                } label: {
                                    Label("Show in Folder", systemImage: "folder")
                                }

                                Button {
                                    infoitem = file.item
                                } label: {
                                    Label("Get Info", systemImage: "info.circle")
                                }

                                Button {
                                    share(file)
                                } label: {
                                    Label("Share", systemImage: "square.and.arrow.up")
                                }

                                Button(role: .destructive) {
                                    requestDelete([file])
                                } label: {
                                    Label(file.isdir ? "Delete Folder" : "Delete", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    requestDelete([file])
                                } label: {
                                    Label(file.isdir ? "Delete Folder" : "Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Large Items")
                        Spacer()
                        if !model.results.isEmpty {
                            Text("\(model.results.count) · \(ByteCountFormatter.string(fromByteCount: model.totalBytes, countStyle: .file))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Large Files & Folders")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if selecting {
                        Button("Cancel") {
                            selecting = false
                            selectedPaths.removeAll()
                        }
                    } else {
                        Button("Close") {
                            model.cancel()
                            dismiss()
                        }
                    }
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if selecting {
                        Button(selectedPaths.count == model.results.count ? "None" : "All") {
                            if selectedPaths.count == model.results.count {
                                selectedPaths.removeAll()
                            } else {
                                selectedPaths = Set(model.results.map { $0.path })
                            }
                        }

                        Button(role: .destructive) {
                            requestDelete(selectedFiles)
                        } label: {
                            Text("Delete (\(selectedPaths.count))")
                        }
                        .disabled(selectedPaths.isEmpty)
                    } else {
                        Button("Select") {
                            selecting = true
                        }
                        .disabled(model.results.isEmpty || model.scanning)
                    }
                }
            }
            .onAppear {
                beginScan()
            }
            .onChange(of: scope) { _ in
                beginScan()
            }
            .onChange(of: kind) { _ in
                beginScan()
            }
            .onChange(of: threshold) { _ in
                beginScan()
            }
            .onChange(of: includeHidden) { _ in
                beginScan()
            }
            .alert(item: $msg) { msg in
                Alert(title: Text(msg.title), message: Text(msg.text), dismissButton: .default(Text("OK")))
            }
            .alert("Delete Files", isPresented: Binding(get: { !pendingDelete.isEmpty }, set: { if !$0 { pendingDelete = [] } })) {
                Button("Cancel", role: .cancel) {
                    pendingDelete = []
                }
                Button("Delete", role: .destructive) {
                    let files = pendingDelete
                    pendingDelete = []
                    delete(files)
                }
            } message: {
                if pendingDelete.count == 1, let file = pendingDelete.first {
                    if file.isdir {
                        Text("Delete folder \(file.name) (\(file.formattedSize)) and everything inside it? This cannot be undone.")
                    } else {
                        Text("Delete \(file.name) (\(file.formattedSize))? This cannot be undone.")
                    }
                } else {
                    let bytes = pendingDelete.reduce(0) { $0 + $1.size }
                    let hasFolders = pendingDelete.contains { $0.isdir }
                    let suffix = hasFolders ? ", including everything inside selected folders" : ""
                    Text("Delete \(pendingDelete.count) items (\(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))\(suffix))? This cannot be undone.")
                }
            }
            .sheet(item: $infoitem) { entry in
                infosheetcontent(entry: entry)
            }
        }
    }

    private var statusline: String {
        var parts = ["\(model.scanned) files scanned"]
        if model.skipped > 0 {
            parts.append("\(model.skipped) inaccessible skipped")
        }
        return parts.joined(separator: " · ")
    }

    private func beginScan() {
        selecting = false
        selectedPaths.removeAll()
        model.scan(
            root: scanRoot,
            minSize: threshold.rawValue,
            includeHidden: includeHidden,
            readsbx: readsbx,
            kind: kind
        )
    }

    private func hasselectedancestor(for path: String) -> Bool {
        var parent = (path as NSString).deletingLastPathComponent
        while !parent.isEmpty && parent != "/" {
            if selectedPaths.contains(parent) {
                return true
            }
            let next = (parent as NSString).deletingLastPathComponent
            if next == parent { break }
            parent = next
        }
        return selectedPaths.contains("/")
    }

    private func toggleSelection(_ file: santanderlargefile) {
        if selectedPaths.contains(file.path) {
            selectedPaths.remove(file.path)
        } else {
            if hasselectedancestor(for: file.path) {
                return
            }
            if file.isdir {
                let prefix = file.path == "/" ? "/" : file.path + "/"
                selectedPaths = selectedPaths.filter { !$0.hasPrefix(prefix) }
            }
            selectedPaths.insert(file.path)
        }
    }

    private func open(_ file: santanderlargefile) {
        model.cancel()
        let item = file.item
        dismiss()
        DispatchQueue.main.async {
            onOpen(item)
        }
    }

    private func reveal(_ file: santanderlargefile) {
        model.cancel()
        let item = file.item
        dismiss()
        DispatchQueue.main.async {
            onReveal(item)
        }
    }

    @MainActor
    private func share(_ file: santanderlargefile) {
        guard readsbx else {
            msg = santandermsg(title: "Share Unavailable", text: "Share is only supported in SBX mode.")
            return
        }
        guard FileManager.default.isReadableFile(atPath: file.path) else {
            msg = santandermsg(title: "Share Failed", text: "File is not readable.")
            return
        }
        presentShareSheet(with: URL(fileURLWithPath: file.path))
    }

    private func requestDelete(_ files: [santanderlargefile]) {
        guard !files.isEmpty else { return }
        guard !model.scanning else {
            msg = santandermsg(title: "Scan in Progress", text: "Stop the scan or wait for it to finish before deleting files.")
            return
        }

        let selected = Set(files.map { $0.path })
        let roots = files.filter { file in
            var parent = (file.path as NSString).deletingLastPathComponent
            while !parent.isEmpty && parent != "/" {
                if selected.contains(parent) {
                    return false
                }
                let next = (parent as NSString).deletingLastPathComponent
                if next == parent { break }
                parent = next
            }
            return !selected.contains("/")
        }
        pendingDelete = roots.isEmpty ? files : roots
    }

    private func delete(_ files: [santanderlargefile]) {
        guard !files.isEmpty else { return }
        guard readsbx else {
            msg = santandermsg(title: "Delete Unavailable", text: "Delete is only supported in SBX mode.")
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {
            var deleted = Set<String>()
            var failures: [String] = []

            for file in files {
                do {
                    try santanderfs.removeItemClearingImmutable(atPath: file.path)
                    deleted.insert(file.path)
                } catch {
                    failures.append("\(file.name): \(error.localizedDescription)")
                }
            }

            DispatchQueue.main.async {
                model.remove(paths: deleted)
                selectedPaths.subtract(deleted)
                if selectedPaths.isEmpty {
                    selecting = false
                }
                if !failures.isEmpty {
                    let preview = failures.prefix(5).joined(separator: "\n")
                    let more = failures.count > 5 ? "\n...and \(failures.count - 5) more" : ""
                    msg = santandermsg(title: "Delete Failed", text: preview + more)
                }
            }
        }
    }

    @ViewBuilder
    private func row(_ file: santanderlargefile) -> some View {
        HStack(spacing: 12) {
            if selecting {
                Image(systemName: selectedPaths.contains(file.path) ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selectedPaths.contains(file.path) ? Color.accentColor : Color.secondary)
                    .frame(width: 22)
            } else {
                Image(systemName: file.isdir ? "folder.fill" : "doc")
                    .foregroundStyle(file.isdir ? Color.accentColor : Color.secondary)
                    .frame(width: 22)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(file.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(file.directory)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }

            Spacer()

            Text(file.formattedSize)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }
}
