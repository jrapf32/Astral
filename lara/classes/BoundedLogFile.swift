import Foundation

// Serialize writes, resets and lifecycle transitions on one file descriptor.
#if compiler(>=6.2)
nonisolated
#endif
final class BoundedLogFile: @unchecked Sendable {
    static let maximumBytes = 4 * 1024 * 1024
    private let lock = NSLock()
    private let url: URL?
    private var handle: FileHandle?
    private var active = true

    init(directory: URL?) {
        url = directory?.appendingPathComponent("lara.log")
    }

    private func openLocked() throws -> FileHandle {
        if let handle { return handle }
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        let manager = FileManager.default
        if !manager.fileExists(atPath: url.path) {
            try Data().write(to: url, options: .withoutOverwriting)
        }
        let attributes = try manager.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw CocoaError(.fileWriteUnknown)
        }
        let file = try FileHandle(forWritingTo: url)
        if try file.seekToEnd() > UInt64(Self.maximumBytes) {
            try file.truncate(atOffset: 0)
            try file.seek(toOffset: 0)
        }
        handle = file
        return file
    }

    private func closeLocked() {
        try? handle?.close()
        handle = nil
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        do {
            let file = try openLocked()
            try file.truncate(atOffset: 0)
            try file.seek(toOffset: 0)
            if !active { closeLocked() }
        } catch { closeLocked() }
    }

    func reopen() {
        lock.lock()
        defer { lock.unlock() }
        active = true
        _ = try? openLocked()
    }

    func close() {
        lock.lock()
        defer { lock.unlock() }
        active = false
        closeLocked()
    }

    func append(_ lines: [String]) {
        guard !lines.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        guard active else { return }
        do {
            let file = try openLocked()
            var offset = try file.offset()
            for line in lines {
                let text = line.utf8.count >= Self.maximumBytes ? "[oversized log entry omitted]" : line
                var data = Data(text.utf8)
                data.append(10)
                let size = UInt64(data.count)
                if offset + size > UInt64(Self.maximumBytes) {
                    try file.truncate(atOffset: 0)
                    try file.seek(toOffset: 0)
                    offset = 0
                }
                try file.write(contentsOf: data)
                offset += size
            }
        } catch { closeLocked() }
    }
}
