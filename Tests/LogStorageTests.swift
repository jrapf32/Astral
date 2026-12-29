import Foundation

@main
struct LogStorageTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let file = root.appendingPathComponent("lara.log")
        let untouched = root.appendingPathComponent("user.txt")
        let expected = Data("keep".utf8)
        try expected.write(to: untouched)
        let limit = BoundedLogFile.maximumBytes
        func read() throws -> Data { try Data(contentsOf: file) }
        try Data(repeating: 42, count: limit + 1).write(to: file)
        let log = BoundedLogFile(directory: root)
        log.reopen()
        var bytes = try read()
        precondition(bytes.isEmpty)
        log.append([String(repeating: "x", count: limit - 1)])
        bytes = try read()
        precondition(bytes.count == limit)
        log.append(["🌱", "after rotation"])
        bytes = try read()
        precondition(bytes == Data("🌱\nafter rotation\n".utf8))
        log.append([String(repeating: "🚀", count: limit / 4)])
        bytes = try read()
        precondition(bytes.count < 256)
        log.close()
        log.append(["ignored"])
        let stopped = try read()
        precondition(stopped == bytes)
        log.reopen()
        DispatchQueue.concurrentPerform(iterations: 256) { index in
            if index % 41 == 0 { log.reset() }
            log.append([String(repeating: "a", count: 65536)])
        }
        bytes = try read()
        precondition(!bytes.isEmpty && bytes.count <= limit)
        log.reset()
        log.close()
        bytes = try read()
        let other = try Data(contentsOf: untouched)
        precondition(bytes.isEmpty && other == expected)
        print("Log storage tests passed")
    }
}
