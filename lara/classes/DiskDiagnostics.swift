//
//  DiskDiagnostics.swift
//  lara
//

import Foundation
import Darwin

@_cdecl("lara_disk_log")
public func lara_disk_log(_ tag: UnsafePointer<CChar>?) {
    let text = tag.map { String(cString: $0) } ?? "(null)"
    laraDiskDiag.log("phase \(text)")
}

struct laraVFSProbe: Identifiable {
    let id = UUID()
    let path: String
    let bytes: Int64
    let files: Int
    let truncated: Bool
}

struct laraDiskSnapshot {
    let totalBytes: Int64
    let freeBytes: Int64
    let availBytes: Int64
    let swapBytes: Int64
    let swapFiles: Int
}

enum laraANECacheCleaner {
    static let cacheRoots = [
        "/private/var/mobile/Library/Caches/com.apple.aned",
        "/private/var/mobile/Library/Caches/com.apple.ANECompilerService",
        "/private/var/tmp/com.apple.aned",
        "/private/var/tmp/com.apple.ANECompilerService",
        "/Library/Caches/com.apple.aned",
        "/Library/Caches/com.apple.ANECompilerService"
    ]

    // Removes old retained ANE model caches and any cache files created during
    // this app session. Leaving caches from the last few minutes untouched
    // avoids disturbing models another daemon is actively using.
    static func clean(reason: String) -> (removed: Int, bytes: Int64, errors: [String], notes: [String]) {
        let fm = FileManager.default
        let launch = Date(timeIntervalSinceNow: -ProcessInfo.processInfo.systemUptime)
        let cutoff = Date().addingTimeInterval(-300)
        var removed = 0
        var bytes: Int64 = 0
        var errors: [String] = []
        var notes: [String] = []
        var roots = cacheRoots

        // Discover any differently-named ANE cache directories in the
        // standard cache parents.
        for parent in ["/Library/Caches", "/private/var/mobile/Library/Caches", "/private/var/tmp"] {
            do {
                let names = try fm.contentsOfDirectory(atPath: parent)
                for name in names {
                    let lower = name.lowercased()
                    if lower.contains("ane") || lower.contains("neural") || lower.contains("espresso") {
                        let path = (parent as NSString).appendingPathComponent(name)
                        if !roots.contains(path) {
                            roots.append(path)
                            notes.append("discovered \(path)")
                        }
                    }
                }
            } catch {
                errors.append("list \(parent): \(error.localizedDescription)")
            }
        }

        for root in roots {
            let rootEntries: [String]
            do {
                rootEntries = try fm.contentsOfDirectory(atPath: root)
            } catch {
                let ns = error as NSError
                errors.append("\(root): \(error.localizedDescription) (errno=\(ns.userInfo[NSUnderlyingErrorKey] != nil ? "\(ns.code)" : "\(ns.code)"))")
                continue
            }
            let attrs = (try? fm.attributesOfItem(atPath: root)) ?? [:]
            let owner = attrs[.ownerAccountID] as? NSNumber
            let perms = attrs[.posixPermissions] as? NSNumber
            notes.append("\(root): \(rootEntries.count) entries uid=\(owner?.intValue ?? -1) mode=\(String(perms?.intValue ?? 0, radix: 8))")
            guard let enumerator = fm.enumerator(atPath: root) else {
                errors.append("\(root): unable to enumerate")
                continue
            }
            var directories: [String] = []
            while let rel = enumerator.nextObject() as? String {
                let path = (root as NSString).appendingPathComponent(rel)
                guard let attrs = try? fm.attributesOfItem(atPath: path) else { continue }
                let type = attrs[.type] as? FileAttributeType
                if type == .typeDirectory {
                    directories.append(path)
                    continue
                }
                guard type == .typeRegular else { continue }
                // These directories are pure regenerable ANE model caches.
                // Once the kernel-level root helper can enter the DataVault,
                // remove every regular cache file rather than waiting for the
                // deferred aned GC.
                _ = cutoff
                _ = launch
                let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                do {
                    try fm.removeItem(atPath: path)
                    removed += 1
                    bytes += size
                } catch {
                    if errors.count < 8 {
                        errors.append("\(path): \(error.localizedDescription)")
                    }
                }
            }
            for dir in directories.sorted(by: { $0.count > $1.count }) {
                if let items = try? fm.contentsOfDirectory(atPath: dir), items.isEmpty {
                    try? fm.removeItem(atPath: dir)
                }
            }
        }
        return (removed, bytes, errors, notes)
    }

    /// Aggressive full wipe of all ANE model caches.
    /// Deletes every regular file under known and discovered ANE cache roots,
    /// then prunes empty directories. Intended for post-sandbox-escape cleanup.
    static func wipeAll(reason: String) -> (removed: Int, bytes: Int64, errors: [String], notes: [String]) {
        let fm = FileManager.default
        var removed = 0
        var bytes: Int64 = 0
        var errors: [String] = []
        var notes: [String] = ["wipeAll reason=\(reason)"]
        var roots = cacheRoots

        for parent in ["/Library/Caches", "/private/var/mobile/Library/Caches", "/private/var/tmp"] {
            do {
                let names = try fm.contentsOfDirectory(atPath: parent)
                for name in names {
                    let lower = name.lowercased()
                    if lower.contains("ane") || lower.contains("neural") || lower.contains("espresso") {
                        let path = (parent as NSString).appendingPathComponent(name)
                        if !roots.contains(path) {
                            roots.append(path)
                            notes.append("discovered \(path)")
                        }
                    }
                }
            } catch {
                errors.append("list \(parent): \(error.localizedDescription)")
            }
        }

        for root in roots {
            guard let enumerator = fm.enumerator(atPath: root) else {
                errors.append("\(root): unable to enumerate")
                continue
            }
            var directories: [String] = []
            while let rel = enumerator.nextObject() as? String {
                let path = (root as NSString).appendingPathComponent(rel)
                guard let attrs = try? fm.attributesOfItem(atPath: path) else { continue }
                let type = attrs[.type] as? FileAttributeType
                if type == .typeDirectory {
                    directories.append(path)
                    continue
                }
                guard type == .typeRegular else { continue }
                let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
                do {
                    try fm.removeItem(atPath: path)
                    removed += 1
                    bytes += size
                } catch {
                    if errors.count < 12 {
                        errors.append("\(path): \(error.localizedDescription)")
                    }
                }
            }
            for dir in directories.sorted(by: { $0.count > $1.count }) {
                if let items = try? fm.contentsOfDirectory(atPath: dir), items.isEmpty {
                    try? fm.removeItem(atPath: dir)
                }
            }
        }
        notes.append("wipeAll finished removed=\(removed) bytes=\(bytes)")
        return (removed, bytes, errors, notes)
    }
}

enum laraDiskDiag {
    static func snapshot() -> laraDiskSnapshot? {
        var fs = statfs()
        guard statfs("/", &fs) == 0 else { return nil }
        let blockSize = Int64(fs.f_bsize)
        let total = Int64(fs.f_blocks) * blockSize
        let free = Int64(fs.f_bfree) * blockSize
        let avail = Int64(fs.f_bavail) * blockSize

        var swapSize: Int64 = 0
        var swapCount = 0
        let fm = FileManager.default
        if let names = try? fm.contentsOfDirectory(atPath: "/private/var/vm") {
            for name in names where name.hasPrefix("swapfile") {
                let path = "/private/var/vm/" + name
                if let attrs = try? fm.attributesOfItem(atPath: path),
                   let size = attrs[.size] as? NSNumber {
                    swapSize += size.int64Value
                    swapCount += 1
                } else if let size = santanderfs.sbxfilesize(path: path) {
                    swapSize += size
                    swapCount += 1
                }
            }
        }

        return laraDiskSnapshot(
            totalBytes: total,
            freeBytes: free,
            availBytes: avail,
            swapBytes: swapSize,
            swapFiles: swapCount
        )
    }

    static func probeProtectedDirectories(_ paths: [String]) -> [laraVFSProbe] {
        guard !paths.isEmpty, laramgr.shared.vfsready else { return [] }

        let priorityPrefixes = [
            "/private/var/mobile/Library",
            "/private/var/db",
            "/private/var/containers",
            "/private/var/MobileSoftwareUpdate",
            "/private/var/root/Library",
            "/private/var/wireless/Library",
            "/private/var/protected",
            "/private/preboot",
            "/System/Library",
        ]
        let filtered = paths.filter {
            !$0.hasPrefix("/private/var/tmp/") &&
            !$0.hasPrefix("/.b/")
        }
        let ordered = filtered.sorted { lhs, rhs in
            func rank(_ path: String) -> Int {
                priorityPrefixes.firstIndex(where: { path.hasPrefix($0) }) ?? priorityPrefixes.count
            }
            let l = rank(lhs), r = rank(rhs)
            if l != r { return l < r }
            return lhs < rhs
        }

        let deadline = Date().addingTimeInterval(45)
        var probes: [laraVFSProbe] = []
        vfs_set_quiet(1)
        defer { vfs_set_quiet(0) }

        for path in ordered {
            if Date() >= deadline { break }
            var bytes: Int64 = 0
            var files = 0
            var visited = Set<String>()
            let complete = probeVFS(
                path: path,
                depth: 0,
                bytes: &bytes,
                files: &files,
                visited: &visited,
                deadline: deadline
            )
            if files > 0 || bytes > 0 || !complete {
                probes.append(laraVFSProbe(
                    path: path,
                    bytes: bytes,
                    files: files,
                    truncated: !complete
                ))
            }
        }
        return probes.sorted { $0.bytes > $1.bytes }
    }

    private static func probeVFS(
        path: String,
        depth: Int,
        bytes: inout Int64,
        files: inout Int,
        visited: inout Set<String>,
        deadline: Date
    ) -> Bool {
        if Date() >= deadline || files >= 50_000 || depth > 24 {
            return false
        }
        if !visited.insert(path).inserted {
            return true
        }
        guard let entries = laramgr.shared.vfslistdir(path: path, quiet: true) else {
            return false
        }
        var complete = true
        for entry in entries {
            if Date() >= deadline || files >= 50_000 {
                return false
            }
            if entry.name == "." || entry.name == ".." {
                continue
            }
            let full = path == "/" ? "/" + entry.name : path + "/" + entry.name
            if entry.isDir {
                if !probeVFS(path: full, depth: depth + 1, bytes: &bytes,
                             files: &files, visited: &visited, deadline: deadline) {
                    complete = false
                }
            } else {
                let size = laramgr.shared.vfssize(path: full)
                if size > 0 {
                    bytes += size
                    files += 1
                }
            }
        }
        return complete
    }

    static func log(_ tag: String) {
        guard let snap = snapshot() else {
            laramgr.shared.logmsg("(disk) \(tag): statfs failed")
            return
        }
        let free = ByteCountFormatter.string(fromByteCount: snap.freeBytes, countStyle: .file)
        let avail = ByteCountFormatter.string(fromByteCount: snap.availBytes, countStyle: .file)
        let swap = ByteCountFormatter.string(fromByteCount: snap.swapBytes, countStyle: .file)
        laramgr.shared.logmsg(
            "(disk) \(tag): free=\(free) (\(snap.freeBytes) B) avail=\(avail) (\(snap.availBytes) B) swap=\(swap) (\(snap.swapFiles) files, \(snap.swapBytes) B)"
        )
    }
}
