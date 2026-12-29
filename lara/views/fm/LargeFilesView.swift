//
//  LargeFilesView.swift
//  lara
//

import SwiftUI
import Combine
import UIKit
import Darwin

@_silgen_name("fs_snapshot_list")
private func lara_fs_snapshot_list(
    _ fd: Int32,
    _ attrlist: UnsafeMutablePointer<attrlist>?,
    _ attrbuf: UnsafeMutableRawPointer?,
    _ attrbufsize: Int,
    _ flags: UInt32
) -> Int32

@_silgen_name("fs_snapshot_delete")
private func lara_fs_snapshot_delete(
    _ fd: Int32,
    _ name: UnsafePointer<CChar>?,
    _ flags: UInt32
) -> Int32

private func laraCString<T>(_ tuple: inout T) -> String {
    withUnsafePointer(to: &tuple) { ptr in
        ptr.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<T>.size) {
            String(cString: $0)
        }
    }
}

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
    case root = "Root (/)"
    case varAlias = "/var"
    case privateVar = "/private/var"
    case mobile = "/private/var/mobile"
    case media = "/private/var/mobile/Media"
    case dataVolume = "/System/Volumes/Data"
    case custom = "Custom Path"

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
    let scannedLogicalBytes: Int64
    let scannedAllocatedBytes: Int64
    let resolvedRoot: String
    let skippedSamples: [String]
    let vfsProbes: [laraVFSProbe]
}

final class santanderlargefilemodel: ObservableObject {
    @Published var results: [santanderlargefile] = []
    @Published var totalBytes: Int64 = 0
    @Published var scanning = false
    @Published var scanned = 0
    @Published var skipped = 0
    @Published var scannedLogicalBytes: Int64 = 0
    @Published var scannedAllocatedBytes: Int64 = 0
    @Published var current = ""
    @Published var scanRoot = ""
    @Published var requestedRoot = ""
    @Published var resolvedRoot = ""
    @Published var scanMode = "SBX"
    @Published var scanKind: santanderLargeItemKind = .both
    @Published var scanMinSize: Int64 = 0
    @Published var scanIncludeHidden = false
    @Published var scanFollowSymlinks = true
    @Published var scanStartedAt: Date?
    @Published var scanFinishedAt: Date?
    @Published var skippedSamples: [String] = []
    @Published var vfsProbes: [laraVFSProbe] = []

    private let stateLock = NSLock()
    private var scanToken = 0
    private var cancelled = false

    func cancel() {
        stateLock.lock()
        cancelled = true
        stateLock.unlock()
    }

    func scan(
        root: String,
        minSize: Int64,
        includeHidden: Bool,
        readsbx: Bool,
        kind: santanderLargeItemKind,
        followSymlinks: Bool
    ) {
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
            self.vfsProbes = []
            self.scannedLogicalBytes = 0
            self.scannedAllocatedBytes = 0
            self.skippedSamples = []
            self.current = root
            self.scanRoot = root
            self.requestedRoot = root
            self.resolvedRoot = root
            self.scanMode = readsbx ? "SBX" : "VFS"
            self.scanKind = kind
            self.scanMinSize = minSize
            self.scanIncludeHidden = includeHidden
            self.scanFollowSymlinks = followSymlinks
            self.scanStartedAt = Date()
            self.scanFinishedAt = nil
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
                followSymlinks: followSymlinks,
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
        scannedLogicalBytes = outcome.scannedLogicalBytes
        scannedAllocatedBytes = outcome.scannedAllocatedBytes
        resolvedRoot = outcome.resolvedRoot
        skippedSamples = outcome.skippedSamples
        vfsProbes = outcome.vfsProbes
        current = ""
        scanFinishedAt = Date()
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
        followSymlinks: Bool,
        isCancelled: () -> Bool,
        progress: (Int, Int, String, [santanderlargefile]) -> Void
    ) -> santanderlargefilescan {
        if readsbx {
            return findlargefilesSBX(
                root: root,
                minSize: minSize,
                includeHidden: includeHidden,
                kind: kind,
                followSymlinks: followSymlinks,
                isCancelled: isCancelled,
                progress: progress
            )
        }
        return findlargefilesVFS(
            root: root,
            minSize: minSize,
            includeHidden: includeHidden,
            kind: kind,
            followSymlinks: followSymlinks,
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

    private static func realpathstring(_ path: String) -> String? {
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(path, &buf) != nil else { return nil }
        let out = String(cString: buf)
        return out.isEmpty ? nil : out
    }

    static func resolvelargescanroot(_ root: String) -> String {
        let normalized = normalizelargescanroot(root)
        return realpathstring(normalized) ?? normalized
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
        guard size > 0 else { return }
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
        followSymlinks: Bool,
        isCancelled: () -> Bool,
        progress: (Int, Int, String, [santanderlargefile]) -> Void
    ) -> santanderlargefilescan {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .fileAllocatedSizeKey]
        let normroot = resolvelargescanroot(root)
        let skipRoots: Set<String> = ["/dev", "/proc", "/System/Volumes/VM"]

        var files: [santanderlargefile] = []
        var dirtotals: [String: Int64] = [:]
        var skipped = 0
        var skippedSamples: [String] = []
        var scanned = 0
        var scannedLogical: Int64 = 0
        var scannedAllocated: Int64 = 0
        var skippedDirPaths: [String] = []
        var lastpublish = 0.0

        func noteskip(_ path: String, _ reason: String) {
            skipped += 1
            if skippedSamples.count < 500 {
                skippedSamples.append("\(path) — \(reason)")
            }
        }

        if skipRoots.contains(normroot) {
            skipped += 1
            skippedSamples.append("\(normroot) — skipped pseudo filesystem")
            return santanderlargefilescan(
                files: [],
                scanned: 0,
                skipped: skipped,
                scannedLogicalBytes: 0,
                scannedAllocatedBytes: 0,
                resolvedRoot: normroot,
                skippedSamples: skippedSamples,
                vfsProbes: []
            )
        }

        var rootst = stat()
        guard stat(normroot, &rootst) == 0 else {
            noteskip(normroot, "unable to stat scan root")
            return santanderlargefilescan(
                files: [],
                scanned: 0,
                skipped: skipped,
                scannedLogicalBytes: 0,
                scannedAllocatedBytes: 0,
                resolvedRoot: normroot,
                skippedSamples: skippedSamples,
                vfsProbes: []
            )
        }

        var visited = Set<String>()
        visited.insert("\(rootst.st_dev):\(rootst.st_ino)")
        var stack: [String] = [normroot]

        while let dir = stack.popLast() {
            if isCancelled() { break }

            let urls: [URL]
            do {
                urls = try fm.contentsOfDirectory(
                    at: URL(fileURLWithPath: dir),
                    includingPropertiesForKeys: Array(keys),
                    options: includeHidden ? [] : [.skipsHiddenFiles]
                )
            } catch {
                noteskip(dir, error.localizedDescription)
                skippedDirPaths.append(dir)
                continue
            }

            for url in urls {
                if isCancelled() { break }
                let path = url.path

                guard let values = try? url.resourceValues(forKeys: keys) else {
                    noteskip(path, "unable to read attributes")
                    continue
                }

                if values.isSymbolicLink == true {
                    if !followSymlinks { continue }
                    var st = stat()
                    guard stat(path, &st) == 0,
                          (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else { continue }
                    let canonical = realpathstring(path) ?? path
                    if skipRoots.contains(canonical) || skipRoots.contains(path) { continue }
                    let key = "\(st.st_dev):\(st.st_ino)"
                    if !visited.insert(key).inserted { continue }
                    stack.append(canonical)
                    continue
                }

                if values.isDirectory == true {
                    if skipRoots.contains(path) { continue }
                    var st = stat()
                    let key: String
                    if stat(path, &st) == 0 {
                        key = "\(st.st_dev):\(st.st_ino)"
                    } else {
                        // stat can be denied for protected directories even
                        // when directory enumeration is allowed. Keep the
                        // directory in the traversal; contentsOfDirectory
                        // below will report a real skip if access is denied.
                        key = "path:\(path)"
                    }
                    if !visited.insert(key).inserted { continue }
                    stack.append(path)
                    continue
                }

                guard values.isRegularFile == true else { continue }
                let size = Int64(values.fileSize ?? 0)
                let allocated = Int64(
                    values.fileAllocatedSize ??
                    values.totalFileAllocatedSize ??
                    values.fileSize ?? 0
                )
                scanned += 1
                scannedLogical += size
                scannedAllocated += allocated
                adddirtotals(path: path, size: size, root: normroot, dirtotals: &dirtotals)
                if size >= minSize {
                    files.append(santanderlargefile(path: path, size: size))
                }

                let now = Date().timeIntervalSince1970
                if now - lastpublish >= 0.25 {
                    lastpublish = now
                    let sorted = largeitems(files: files, dirtotals: dirtotals, minSize: minSize, kind: kind)
                    let parent = (path as NSString).deletingLastPathComponent
                    progress(scanned, skipped, parent.isEmpty ? "/" : parent, sorted)
                }
            }
        }

        let sorted = largeitems(files: files, dirtotals: dirtotals, minSize: minSize, kind: kind)
        progress(scanned, skipped, normroot, sorted)
        return santanderlargefilescan(
            files: sorted,
            scanned: scanned,
            skipped: skipped,
            scannedLogicalBytes: scannedLogical,
            scannedAllocatedBytes: scannedAllocated,
            resolvedRoot: normroot,
            skippedSamples: skippedSamples,
            vfsProbes: []
        )
    }

    private static func findlargefilesVFS(
        root: String,
        minSize: Int64,
        includeHidden: Bool,
        kind: santanderLargeItemKind,
        followSymlinks: Bool,
        isCancelled: () -> Bool,
        progress: (Int, Int, String, [santanderlargefile]) -> Void
    ) -> santanderlargefilescan {
        let mgr = laramgr.shared
        let normroot = resolvelargescanroot(root)
        let skipRoots: Set<String> = ["/dev", "/proc", "/System/Volumes/VM"]
        _ = followSymlinks

        var stack: [(path: String, depth: Int)] = [(normroot, 0)]
        var visited = Set<String>()
        var files: [santanderlargefile] = []
        var dirtotals: [String: Int64] = [:]
        var skipped = 0
        var skippedSamples: [String] = []
        var scanned = 0
        var scannedLogical: Int64 = 0
        var lastpublish = 0.0

        func noteskip(_ path: String, _ reason: String) {
            skipped += 1
            if skippedSamples.count < 500 {
                skippedSamples.append("\(path) — \(reason)")
            }
        }

        while let entry = stack.popLast() {
            if isCancelled() { break }
            if entry.depth > 32 {
                noteskip(entry.path, "maximum depth reached")
                continue
            }
            if skipRoots.contains(entry.path) {
                noteskip(entry.path, "skipped pseudo filesystem")
                continue
            }
            if !visited.insert(entry.path).inserted {
                continue
            }
            guard let entries = mgr.vfslistdir(path: entry.path) else {
                noteskip(entry.path, "unable to list directory")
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
                if size > 0 {
                    scannedLogical += size
                    adddirtotals(path: full, size: size, root: normroot, dirtotals: &dirtotals)
                }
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
        return santanderlargefilescan(
            files: sorted,
            scanned: scanned,
            skipped: skipped,
            scannedLogicalBytes: scannedLogical,
            scannedAllocatedBytes: scannedLogical,
            resolvedRoot: normroot,
            skippedSamples: skippedSamples,
            vfsProbes: []
        )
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
    @State private var includeHidden = true
    @State private var followSymlinks = true
    @State private var customPath = "/var"

    @State private var selecting = false
    @State private var selectedPaths = Set<String>()
    @State private var pendingDelete: [santanderlargefile] = []
    @State private var pendingSnapshotDelete = false
    @State private var infoitem: santanderitem?
    @State private var msg: santandermsg?

    private var scanRoot: String {
        switch scope {
        case .folder:
            return rootPath
        case .root:
            return "/"
        case .varAlias:
            return "/var"
        case .privateVar:
            return "/private/var"
        case .mobile:
            return "/private/var/mobile"
        case .media:
            return "/private/var/mobile/Media"
        case .dataVolume:
            return "/System/Volumes/Data"
        case .custom:
            return customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        }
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

                    if scope == .custom {
                        TextField("/path/to/scan", text: $customPath)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .onSubmit {
                                beginScan()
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

                    Toggle("Follow Directory Symlinks", isOn: $followSymlinks)
                        .disabled(!readsbx)

                    if scope != .custom {
                        Text(scanRoot)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                } header: {
                    Text("Scan")
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        if scope == .custom {
                            Text("Enter an absolute path, then tap Scan.")
                        }
                        if kind != .files {
                            Text("Folder sizes are the sum of scanned file sizes inside them.")
                        }
                        if readsbx {
                            Text("Symlinked directories and duplicate mount aliases are followed once per underlying directory.")
                        }
                        if !readsbx {
                            Text("VFS scans only see entries already present in the namecache, so some folders may be missing or incomplete.")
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

                    if !model.scanning && model.scanned > 0 {
                        Menu {
                            Button {
                                shareReport()
                            } label: {
                                Label("Share Report", systemImage: "square.and.arrow.up")
                            }

                            Button {
                                copyReport()
                            } label: {
                                Label("Copy Report", systemImage: "doc.on.doc")
                            }

                            if readsbx {
                                Divider()
                                Button(role: .destructive) {
                                    cleanANECache()
                                } label: {
                                    Label("Clean ANE Model Cache", systemImage: "sparkles")
                                }
                                Button(role: .destructive) {
                                    pendingSnapshotDelete = true
                                } label: {
                                    Label("Delete APFS Snapshots", systemImage: "externaldrive.badge.xmark")
                                }
                            }
                        } label: {
                            Label("Create Storage Report", systemImage: "doc.text")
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
                if scope != .custom {
                    beginScan()
                }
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
            .onChange(of: followSymlinks) { _ in
                if scope != .custom {
                    beginScan()
                }
            }
            .alert(item: $msg) { msg in
                Alert(title: Text(msg.title), message: Text(msg.text), dismissButton: .default(Text("OK")))
            }
            .alert("Delete APFS Snapshots", isPresented: $pendingSnapshotDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete All", role: .destructive) {
                    deleteAllSnapshots()
                }
            } message: {
                Text("Deletes every APFS snapshot on mounted APFS volumes except the currently booted root. Snapshot-pinned blocks are freed immediately. This cannot be undone.")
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

    private func formatbytes(_ bytes: Int64) -> String {
        let pretty = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        return "\(pretty) (\(bytes) bytes)"
    }

    private func sysctlstring(_ name: String) -> String {
        var size = 0
        if sysctlbyname(name, nil, &size, nil, 0) != 0 || size <= 0 {
            return ""
        }
        var buffer = [CChar](repeating: 0, count: size)
        if sysctlbyname(name, &buffer, &size, nil, 0) != 0 {
            return ""
        }
        return String(cString: buffer)
    }

    private func filesystemlines() -> [String] {
        let keys: Set<URLResourceKey> = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeIsRootFileSystemKey
        ]
        var paths = [
            "/",
            "/private/var",
            "/private/var/mobile",
            "/private/var/mobile/Media",
            "/System/Volumes/Data",
            "/System/Volumes/Preboot",
            "/System/Volumes/Update"
        ]
        if let mounted = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: Array(keys), options: []) {
            for url in mounted where !paths.contains(url.path) {
                paths.append(url.path)
            }
        }

        var lines: [String] = []
        var seen = Set<String>()
        for path in paths {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            guard let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: keys) else {
                lines.append("  \(path): attributes unavailable")
                continue
            }
            let total = Int64(values.volumeTotalCapacity ?? 0)
            let free = Int64(values.volumeAvailableCapacity ?? 0)
            var parts = ["total=\(formatbytes(total))", "available=\(formatbytes(free))"]
            if let important = values.volumeAvailableCapacityForImportantUsage {
                parts.append("availableForImportantUsage=\(formatbytes(important))")
            }
            let name = values.volumeName ?? ""
            let isroot = values.volumeIsRootFileSystem == true ? " root" : ""
            let line = "  \(path) [\(name)\(isroot)] — \(parts.joined(separator: ", "))"
            if seen.insert(line).inserted {
                lines.append(line)
            }
        }
        return lines.isEmpty ? ["  (volume information unavailable)"] : lines
    }

    private func mountlines() -> [String] {
        var mnt: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&mnt, MNT_NOWAIT)
        guard count > 0, let mnt else {
            return ["  (getmntinfo failed errno=\(errno))"]
        }
        var lines: [String] = []
        for i in 0..<Int(count) {
            var fs = mnt[i]
            let on = laraCString(&fs.f_mntonname)
            let from = laraCString(&fs.f_mntfromname)
            let fstype = laraCString(&fs.f_fstypename)
            let blockSize = UInt64(fs.f_bsize)
            let total = UInt64(fs.f_blocks) * blockSize
            let free = UInt64(fs.f_bfree) * blockSize
            let avail = UInt64(fs.f_bavail) * blockSize
            let flags = fs.f_flags
            let isSnapshot = (flags & UInt32(MNT_SNAPSHOT)) != 0
            let flagText = String(format: "0x%x", flags)
            lines.append(
                "  \(on) on \(from) [\(fstype)\(isSnapshot ? " SNAPSHOT" : "")] total=\(formatbytes(Int64(total))) free=\(formatbytes(Int64(free))) avail=\(formatbytes(Int64(avail))) flags=\(flagText)"
            )
        }
        return lines
    }

    private func snapshotlines() -> [String] {
        var out: [String] = []
        var paths: [String] = ["/"]
        var mnt: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&mnt, MNT_NOWAIT)
        if count > 0, let mnt {
            for i in 0..<Int(count) {
                var fs = mnt[i]
                let type = laraCString(&fs.f_fstypename)
                guard type == "apfs" else { continue }
                let on = laraCString(&fs.f_mntonname)
                if !on.isEmpty && !paths.contains(on) {
                    paths.append(on)
                }
            }
        }
        for path in paths {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            let fd = Darwin.open(path, O_RDONLY | O_DIRECTORY)
            guard fd >= 0 else {
                out.append("  \(path): open failed errno=\(errno)")
                continue
            }
            defer { Darwin.close(fd) }

            var al = attrlist()
            al.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
            al.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_NAME)

            var found = false
            var failed = false
            for _ in 0..<8 {
                var buf = [UInt8](repeating: 0, count: 65536)
                let n = buf.withUnsafeMutableBytes { raw -> Int32 in
                    lara_fs_snapshot_list(fd, &al, raw.baseAddress, raw.count, 0)
                }
                if n < 0 {
                    out.append("  \(path): fs_snapshot_list failed errno=\(errno)")
                    failed = true
                    break
                }
                if n == 0 { break }

                var offset = 0
                for _ in 0..<Int(n) {
                    guard offset + 4 <= buf.count else { break }
                    let length = buf.withUnsafeBytes {
                        $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
                    }
                    guard length >= 4, offset + Int(length) <= buf.count else { break }
                    var field = offset + 4
                    let groupEnd = offset + Int(length)
                    if field + 20 <= groupEnd {
                        let common = buf.withUnsafeBytes {
                            $0.loadUnaligned(fromByteOffset: field, as: UInt32.self)
                        }
                        field += 20
                        if common & UInt32(ATTR_CMN_ERROR) != 0, field + 4 <= groupEnd {
                            field += 4
                        }
                        if common & UInt32(ATTR_CMN_NAME) != 0, field + 8 <= groupEnd {
                            let refOff = buf.withUnsafeBytes {
                                $0.loadUnaligned(fromByteOffset: field, as: Int32.self)
                            }
                            let attrLen = buf.withUnsafeBytes {
                                $0.loadUnaligned(fromByteOffset: field + 4, as: UInt32.self)
                            }
                            let start = field + Int(refOff)
                            if start >= 0, start < buf.count {
                                let maxLen = min(Int(attrLen), buf.count - start)
                                let slice = buf[start..<(start + maxLen)]
                                let name = String(decoding: slice, as: UTF8.self)
                                    .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                                if !name.isEmpty {
                                    out.append("  \(path): snapshot \(name)")
                                    found = true
                                }
                            }
                        }
                    }
                    offset = groupEnd
                }
            }
            if !found && !failed {
                out.append("  \(path): no snapshots listed (or permission denied)")
            }
        }
        return out.isEmpty ? ["  (no paths checked)"] : out
    }

    private func apfsMountPaths() -> [String] {
        var paths: [String] = ["/"]
        var mnt: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&mnt, MNT_NOWAIT)
        if count > 0, let mnt {
            for i in 0..<Int(count) {
                var fs = mnt[i]
                let type = laraCString(&fs.f_fstypename)
                guard type == "apfs" else { continue }
                let on = laraCString(&fs.f_mntonname)
                if !on.isEmpty && !paths.contains(on) {
                    paths.append(on)
                }
            }
        }
        return paths
    }

    private func listSnapshots(at path: String) -> (names: [String], error: String?) {
        let fd = Darwin.open(path, O_RDONLY | O_DIRECTORY)
        guard fd >= 0 else { return ([], "open failed errno=\(errno)") }
        defer { Darwin.close(fd) }

        var al = attrlist()
        al.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        al.commonattr = attrgroup_t(ATTR_CMN_RETURNED_ATTRS) | attrgroup_t(ATTR_CMN_NAME)

        var names: [String] = []
        for _ in 0..<8 {
            var buf = [UInt8](repeating: 0, count: 65536)
            let n = buf.withUnsafeMutableBytes { raw -> Int32 in
                lara_fs_snapshot_list(fd, &al, raw.baseAddress, raw.count, 0)
            }
            if n < 0 { return (names, "fs_snapshot_list failed errno=\(errno)") }
            if n == 0 { break }
            var offset = 0
            for _ in 0..<Int(n) {
                guard offset + 4 <= buf.count else { break }
                let length = buf.withUnsafeBytes {
                    $0.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
                }
                guard length >= 4, offset + Int(length) <= buf.count else { break }
                let groupEnd = offset + Int(length)
                var field = offset + 4
                if field + 20 <= groupEnd {
                    let common = buf.withUnsafeBytes {
                        $0.loadUnaligned(fromByteOffset: field, as: UInt32.self)
                    }
                    field += 20
                    if common & UInt32(ATTR_CMN_ERROR) != 0, field + 4 <= groupEnd {
                        field += 4
                    }
                    if common & UInt32(ATTR_CMN_NAME) != 0, field + 8 <= groupEnd {
                        let refOff = buf.withUnsafeBytes {
                            $0.loadUnaligned(fromByteOffset: field, as: Int32.self)
                        }
                        let attrLen = buf.withUnsafeBytes {
                            $0.loadUnaligned(fromByteOffset: field + 4, as: UInt32.self)
                        }
                        let start = field + Int(refOff)
                        if start >= 0, start < buf.count {
                            let maxLen = min(Int(attrLen), buf.count - start)
                            let slice = buf[start..<(start + maxLen)]
                            let name = String(decoding: slice, as: UTF8.self)
                                .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                            if !name.isEmpty && !names.contains(name) { names.append(name) }
                        }
                    }
                }
                offset = groupEnd
            }
        }
        return (names, nil)
    }

    private func cleanANECache() {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = laraANECacheCleaner.clean(reason: "manual")
            let freed = ByteCountFormatter.string(
                fromByteCount: result.bytes, countStyle: .file)
            var text = "Removed \(result.removed) cached ANE files, freed \(freed)."
            if !result.errors.isEmpty {
                text += "\nErrors: " + result.errors.prefix(5).joined(separator: "\n")
            }
            if !result.notes.isEmpty {
                text += "\n" + result.notes.prefix(5).joined(separator: "\n")
            }
            DispatchQueue.main.async {
                msg = santandermsg(title: "ANE Cache Cleanup", text: text)
            }
        }
    }

    private func deleteAllSnapshots() {
        DispatchQueue.global(qos: .userInitiated).async {
            let before = laraDiskDiag.snapshot()?.freeBytes ?? 0
            var deleted = 0
            var failures: [String] = []
            for path in apfsMountPaths() {
                let listed = listSnapshots(at: path)
                if let error = listed.error {
                    failures.append("\(path): \(error)")
                    continue
                }
                // Never delete the root snapshot that backs the sealed system
                // volume; the kernel rejects it anyway.
                let removable = listed.names.filter { !$0.hasPrefix("com.apple.os.update-") }
                guard !removable.isEmpty else { continue }
                let fd = Darwin.open(path, O_RDONLY | O_DIRECTORY)
                guard fd >= 0 else {
                    failures.append("\(path): open failed errno=\(errno)")
                    continue
                }
                defer { Darwin.close(fd) }
                for name in removable {
                    errno = 0
                    let r = name.withCString { lara_fs_snapshot_delete(fd, $0, 0) }
                    if r == 0 {
                        deleted += 1
                    } else {
                        failures.append("\(path)/\(name): errno=\(errno) \(String(cString: strerror(errno)))")
                    }
                }
            }
            let after = laraDiskDiag.snapshot()?.freeBytes ?? before
            let freed = max(0, after - before)
            DispatchQueue.main.async {
                var text = "Deleted \(deleted) snapshot(s)."
                if freed > 0 {
                    text += "\nFreed \(ByteCountFormatter.string(fromByteCount: freed, countStyle: .file))."
                }
                if !failures.isEmpty {
                    text += "\nFailed: " + failures.prefix(5).joined(separator: "\n")
                }
                msg = santandermsg(title: deleted > 0 || freed > 0 ? "Snapshot Cleanup Complete" : "No Snapshots Deleted", text: text)
            }
        }
    }

    private func makereport() -> String {
        let iso = ISO8601DateFormatter()
        let started = model.scanStartedAt.map { iso.string(from: $0) } ?? "unknown"
        let finished = model.scanFinishedAt.map { iso.string(from: $0) } ?? "unknown"
        let appversion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let appbuild = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
        let device = devicemachine()
        let osversion = sysctlstring("kern.osproductversion")
        let osbuild = sysctlstring("kern.osversion")
        let runtimeos = ProcessInfo.processInfo.operatingSystemVersionString
        let minlabel = ByteCountFormatter.string(fromByteCount: model.scanMinSize, countStyle: .file)

        var lines: [String] = []
        lines.append("Astral Storage Report v1")
        lines.append("Generated: \(iso.string(from: Date()))")
        lines.append("Device: \(device)")
        lines.append("OS: \(osversion.isEmpty ? runtimeos : osversion) (\(osbuild.isEmpty ? "build unknown" : osbuild))")
        lines.append("Runtime OS string: \(runtimeos)")
        lines.append("App: \(appversion) (\(appbuild))")
        lines.append("")
        lines.append("Scan")
        lines.append("----")
        lines.append("Mode: \(model.scanMode)")
        lines.append("VFS ready at report time: \(laramgr.shared.vfsready ? "yes" : "no")")
        lines.append("Requested path: \(model.requestedRoot)")
        lines.append("Resolved path: \(model.resolvedRoot)")
        lines.append("Recursive: yes")
        lines.append("Follow directory symlinks: \(model.scanFollowSymlinks ? "yes" : "no")")
        lines.append("Include hidden: \(model.scanIncludeHidden ? "yes" : "no")")
        lines.append("Item kinds: \(model.scanKind.rawValue)")
        lines.append("Minimum size: \(minlabel) (\(model.scanMinSize) bytes)")
        lines.append("Started: \(started)")
        lines.append("Finished: \(finished)")
        lines.append("Files scanned: \(model.scanned)")
        lines.append("Skipped/inaccessible: \(model.skipped)")
        lines.append("Scanned logical bytes: \(formatbytes(model.scannedLogicalBytes))")
        lines.append("Scanned allocated bytes: \(formatbytes(model.scannedAllocatedBytes))")
        lines.append("Results: \(model.results.count) items, \(formatbytes(model.totalBytes))")
        lines.append("")
        lines.append("Filesystems")
        lines.append("-----------")
        lines.append(contentsOf: filesystemlines())
        lines.append("")
        lines.append("Mounted Filesystems")
        lines.append("-------------------")
        lines.append(contentsOf: mountlines())
        lines.append("")
        lines.append("APFS Snapshots")
        lines.append("--------------")
        lines.append(contentsOf: snapshotlines())
        lines.append("")
        lines.append("Storage Accounting")
        lines.append("------------------")
        if let snap = laraDiskDiag.snapshot() {
            let used = snap.totalBytes - snap.freeBytes
            lines.append("  Total: \(formatbytes(snap.totalBytes))")
            lines.append("  Used (total - free): \(formatbytes(used))")
            lines.append("  Free: \(formatbytes(snap.freeBytes))")
            lines.append("  Available: \(formatbytes(snap.availBytes))")
            lines.append("  Swap: \(formatbytes(snap.swapBytes)) (\(snap.swapFiles) files)")
            let unaccountedAllocated = used - model.scannedAllocatedBytes
            let unaccountedLogical = used - model.scannedLogicalBytes
            lines.append("  Scanned allocated: \(formatbytes(model.scannedAllocatedBytes))")
            lines.append("  Scanned logical: \(formatbytes(model.scannedLogicalBytes))")
            lines.append("  Not accounted (used - scanned allocated): \(formatbytes(unaccountedAllocated))")
            lines.append("  Not accounted (used - scanned logical): \(formatbytes(unaccountedLogical))")
        } else {
            lines.append("  (statfs unavailable)")
        }
        lines.append("")
        lines.append("Access")
        lines.append("------")
        lines.append("  uid=\(getuid()) euid=\(geteuid()) sandbox_escape=\(laramgr.shared.sbxready ? "yes" : "no") root_cred=\(geteuid() == 0 ? "yes" : "no")")
        lines.append("")
        lines.append("Items (sorted by size, largest first)")
        lines.append("--------------------------------------")
        let maxitems = 1000
        if model.results.isEmpty {
            lines.append("(none)")
        } else {
            for (index, item) in model.results.prefix(maxitems).enumerated() {
                let kindlabel = item.isdir ? "Folder" : "File"
                lines.append("\(index + 1). [\(kindlabel)] \(formatbytes(item.size))")
                lines.append("   \(item.path)")
            }
            if model.results.count > maxitems {
                lines.append("")
                lines.append("(\(model.results.count - maxitems) additional items omitted)")
            }
        }
        if !model.skippedSamples.isEmpty {
            lines.append("")
            lines.append("Skipped / inaccessible paths (sample)")
            lines.append("-------------------------------------")
            for sample in model.skippedSamples {
                lines.append("  \(sample)")
            }
        }
        lines.append("")
        lines.append("End of report")
        return lines.joined(separator: "\n")
    }

    @MainActor
    private func shareReport() {
        let text = makereport()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "astral-storage-report-\(formatter.string(from: Date())).txt"
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(filename)
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            presentShareSheet(with: url)
        } catch {
            msg = santandermsg(title: "Report Failed", text: error.localizedDescription)
        }
    }

    @MainActor
    private func copyReport() {
        UIPasteboard.general.string = makereport()
        msg = santandermsg(title: "Report Copied", text: "Storage report copied to the clipboard.")
    }

    private func beginScan() {
        let root = scanRoot
        guard !root.isEmpty, root.hasPrefix("/") else {
            msg = santandermsg(title: "Invalid Path", text: "Enter an absolute path starting with /.")
            return
        }
        if readsbx && !FileManager.default.fileExists(atPath: root) {
            msg = santandermsg(title: "Path Not Found", text: "\(root) does not exist or is not accessible.")
            return
        }

        selecting = false
        selectedPaths.removeAll()
        model.scan(
            root: root,
            minSize: threshold.rawValue,
            includeHidden: includeHidden,
            readsbx: readsbx,
            kind: kind,
            followSymlinks: followSymlinks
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
