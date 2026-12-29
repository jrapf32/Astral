//
//  DiskDiagnostics.swift
//  lara
//

import Foundation
import Darwin

struct laraDiskSnapshot {
    let totalBytes: Int64
    let freeBytes: Int64
    let availBytes: Int64
    let swapBytes: Int64
    let swapFiles: Int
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
