import Foundation
import Darwin

// Standalone macOS regression tests. Only compile Logger.swift and this file.
@main
struct LoggerRegression {
    static func settle(_ logger: Logger) {
        logger.waitForWrites()
        var done = false
        DispatchQueue.main.async { done = true }
        let deadline = Date().addingTimeInterval(10)
        while !done && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        precondition(done, "Display updates did not finish")
    }

    static func main() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }
        let file = directory.appendingPathComponent("lara.log")
        let logger = Logger(directory: directory)
        settle(logger)
        precondition(logger.fileError == nil)

        for i in 0..<50 {
            logger.capture()
            logger.capture()
            let text = "cycle-\(i)-🌱"
            let bytes = Array(text.utf8)
            FileHandle.standardOutput.write(Data(bytes.dropLast(2)))
            FileHandle.standardOutput.write(Data(bytes.suffix(2)))
            logger.stopcapture()
            logger.stopcapture()
            settle(logger)
            precondition(logger.logs.last == text, "Lost or merged final line")
            precondition(fcntl(STDOUT_FILENO, F_GETFD) >= 0 && fcntl(STDERR_FILENO, F_GETFD) >= 0)
        }

        logger.clear()
        logger.clear()
        logger.log("after-clear")
        settle(logger)
        let saved = try String(contentsOf: file, encoding: .utf8)
        precondition(saved == "after-clear\n" && logger.logs == ["after-clear"])
        precondition(!logger.clearing)
        for i in 0..<4010 { logger.enclosedlog("entry-\(i)") }
        settle(logger)
        precondition(logger.logs.count == 4000 && logger.logs.last == "entry-4009")
        precondition(Logger.displayText(String(repeating: "x", count: 70000)).hasSuffix("[truncated]"))

        let missing = directory.appendingPathComponent("missing")
        weak var released: Logger?
        do {
            let temporary = Logger(directory: missing)
            released = temporary
            settle(temporary)
            precondition(temporary.fileError != nil)
            try fm.createDirectory(at: missing, withIntermediateDirectories: false)
            temporary.retryFile()
            settle(temporary)
            precondition(temporary.fileError == nil)
            temporary.capture()
            temporary.stopcapture()
            settle(temporary)
        }
        precondition(released == nil, "Logger retained after stopping capture")
        print("Logger regression tests passed")
    }
}
