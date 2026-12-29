//
//  Logger.swift
//  mowiwewgewawt
//  bacon why would you do that
//  teehee :3
//  yeah yeah teehee all you want 
//
//  I love that you just straight skidded this from jessi lmfao
//  skidding is my specialty.
//
//  Created by roooot on 15.11.25.
//

import Foundation
import Darwin
import Combine

let globallogger = Logger()

#if compiler(>=6.2)
nonisolated
#endif
class Logger: ObservableObject {
    @Published var logs: [String] = []

    private var lastMessage: String?
    private var repeatCount = 0
    private var lastWasDivider = false
    private var pendingDivider = false
    private let captureQueue = DispatchQueue(label: "lara.console.capture")
    private var reader: DispatchSourceRead?
    private var pendingBytes: [UInt8] = []
    private var truncatedLine = false
    private var ogstdout: Int32 = -1
    private var ogstderr: Int32 = -1
    // The file queue exclusively owns the handle. Never wait on it from the UI.
    private let fileQueue = DispatchQueue(label: "lara.log.files", qos: .utility)
    private let retryGate = DispatchSemaphore(value: 1)
    private let clearGate = DispatchSemaphore(value: 1)
    private let logURL: URL?
    private var fileHandle: FileHandle?
    private var writeFailed = false
    @Published private(set) var fileError: String?
    @Published private(set) var clearing = false
    private var dividersDisabled: Bool {
        (UserDefaults.standard.object(forKey: "loggerNoBS") as? Bool) ?? true
    }
    private let ignoredLogSubstrings = [
        "Faulty glyph",
        "outline detected - replacing with a space/null glyph",
        "Gesture:",
        "tcp_output [",
        "Error Domain=",
        "com.apple.UIKit.dragInitiation",
        "OSLOG",
        "_UISystemGestureGateGestureRecognizer",
        "NSError",
        "UITouch",
        "com.apple",
        "gestureRecognizers",
        "graph: {(",
        "UILongPressGestureRecognizer",
        "UIScrollViewPanGestureRecognizer",
        "UIScrollViewDelayedTouchesBeganGestureRecognizer",
        "_UISwipeActionPanGestureRecognizer",
        "_UISecondaryClickDriverGestureRecognizer",
        "SwiftUI.UIHostingViewDebugLayer",
        "ValueType:",
        "EventType:",
        "AttributeDataLength:",
        "AttributeData:",
        "SenderID:",
        "Timestamp:",
        "TransducerType:",
        "TransducerIndex:",
        "GenerationCount:",
        "WillUpdateMask:",
        "DidUpdateMask:",
        "Pressure:",
        "AuxiliaryPressure:",
        "TiltX:",
        "TiltY:",
        "MajorRadius:",
        "MinorRadius:",
        "Accuracy:",
        "Quality:",
        "Density:",
        "Irregularity:",
        "Range:",
        "Touch:",
        "Events:",
        "ChildEvents:",
        "DisplayIntegrated:",
        "BuiltIn:",
        "EventMask:",
        "ButtonMask:",
        "Flags:",
        "Identity:",
        "Twist:",
        "X:",
        "Y:",
        "Z:",
        "Total Latency:",
        "Timestamp type:",
        "lara[",
        "};",
        "NSLayoutConstraint",
        "   \"",
    ]

    init(directory: URL? = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first) {
        logURL = directory?.appendingPathComponent("lara.log")
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let header = "lara started: " + formatter.string(from: Date())
        logs = [header]
        lastWasDivider = true
        fileQueue.async { self.resetFile(Data((header + "\n").utf8)) }
    }

    // The row count alone does not bound a group receiving messages forever.
    static func displayText(_ text: String) -> String {
        guard text.utf8.count > 65536 else { return text }
        return String(decoding: text.utf8.prefix(65536), as: UTF8.self) + " … [truncated]"
    }

    // Call these helpers from the main queue with the rest of the display update.
    private func beginGroup() {
        lastWasDivider = true
        pendingDivider = false
        lastMessage = nil
        repeatCount = 0
    }

    private func trimRows() {
        if logs.count > 4000 {
            logs.removeFirst(logs.count - 4000)
        }
    }

    func log(_ original: String) {
        let message = Self.displayText(original)
        DispatchQueue.main.async {
            let grouped = !self.dividersDisabled
            if grouped && self.pendingDivider {
                self.beginGroup()
            }
            self.pendingDivider = false

            if message == self.lastMessage, let index = self.logs.indices.last {
                // Replace only the counter, preserving preceding lines and multiline messages.
                var row = self.logs[index]
                if self.repeatCount > 0 {
                    let suffix = " (\(self.repeatCount + 1)x)"
                    if row.hasSuffix(suffix) { row.removeLast(suffix.count) }
                }
                self.repeatCount += 1
                self.logs[index] = row + " (\(self.repeatCount + 1)x)"
            } else {
                self.repeatCount = 0
                if grouped && !self.lastWasDivider, let index = self.logs.indices.last,
                   self.logs[index].utf8.count + message.utf8.count < 65536 {
                    self.logs[index] += "\n" + message
                } else {
                    self.logs.append(message)
                    self.trimRows()
                }
                self.lastMessage = message
            }
            self.lastWasDivider = false
        }

        appendToFile([original])
        emit(original)
    }

    func divider() {
        if dividersDisabled { return }
        DispatchQueue.main.async { self.beginGroup() }
    }

    func enclosedlog(_ message: String) {
        if dividersDisabled {
            log(message)
            return
        }
        DispatchQueue.main.async {
            self.beginGroup()
            self.logs.append(Self.displayText(message))
            self.trimRows()
            self.lastWasDivider = false
            self.pendingDivider = true
        }
    }

    func flushdivider() {
        if dividersDisabled { return }
        DispatchQueue.main.async {
            if self.pendingDivider { self.beginGroup() }
        }
    }

    func clear() {
        // Enqueue the reset before returning so a subsequent log cannot be erased.
        guard clearGate.wait(timeout: .now()) == .success else { return }
        DispatchQueue.main.async {
            self.clearing = true
            self.logs.removeAll()
            self.beginGroup()
        }
        captureQueue.async {
            self.pendingBytes.removeAll(keepingCapacity: false)
            self.truncatedLine = false
        }
        fileQueue.async {
            self.resetFile(Data())
            DispatchQueue.main.async {
                self.clearing = false
                self.clearGate.signal()
            }
        }
    }

    private func redirect(_ source: Int32, to destination: Int32) -> Bool {
        while Darwin.dup2(source, destination) == -1 {
            if errno != EINTR { return false }
        }
        return true
    }

    func capture() {
        captureQueue.sync {
            guard reader == nil else { return }

            // Save both destinations before changing either standard descriptor.
            let out = Darwin.dup(STDOUT_FILENO)
            guard out >= 0 else { return }
            let err = Darwin.dup(STDERR_FILENO)
            guard err >= 0 else {
                Darwin.close(out)
                return
            }
            var ends: [Int32] = [-1, -1]
            guard Darwin.pipe(&ends) == 0 else {
                Darwin.close(out)
                Darwin.close(err)
                return
            }
            let input = ends[0], output = ends[1]
            defer { Darwin.close(output) }
            let flags = fcntl(input, F_GETFL)
            guard flags >= 0, fcntl(input, F_SETFL, flags | O_NONBLOCK) == 0,
                  redirect(output, to: STDOUT_FILENO) else {
                Darwin.close(input)
                Darwin.close(out)
                Darwin.close(err)
                return
            }

            let capturesError = redirect(output, to: STDERR_FILENO)
            if !capturesError && redirect(out, to: STDOUT_FILENO) {
                Darwin.close(input)
                Darwin.close(out)
                Darwin.close(err)
                return
            }
            // If rollback failed, keep draining stdout until it can be restored.
            ogstdout = out
            if capturesError { ogstderr = err } else { Darwin.close(err) }
            let source = DispatchSource.makeReadSource(fileDescriptor: input, queue: captureQueue)
            source.setEventHandler { [weak self] in
                guard let self, self.reader?.handle == UInt(input) else { return }
                self.drain(input, finishing: false)
            }
            source.setCancelHandler { Darwin.close(input) }
            reader = source
            source.resume()
        }
    }

    func stopcapture() {
        // Flush outside the reader queue so it can drain a full pipe.
        _ = fflush(stdout)
        _ = fflush(stderr)
        captureQueue.sync {
            guard let source = reader else { return }
            if ogstderr >= 0 {
                guard redirect(ogstderr, to: STDERR_FILENO) else { return }
                Darwin.close(ogstderr)
                ogstderr = -1
            }
            if ogstdout >= 0 {
                guard redirect(ogstdout, to: STDOUT_FILENO) else { return }
            }
            reader = nil
            drain(Int32(source.handle), finishing: true)
            source.cancel()
            if ogstdout >= 0 {
                Darwin.close(ogstdout)
                ogstdout = -1
            }

            fileQueue.async {
                do { try self.fileHandle?.synchronize() }
                catch { self.reportFileError(error) }
                self.closeFile()
            }
        }
    }

    // Only the serial reader queue touches pending bytes. Split before decoding
    // so a UTF-8 scalar spanning two reads is preserved.
    private func drain(_ input: Int32, finishing: Bool) {
        var bytes = [UInt8](repeating: 0, count: 8192)
        var lines: [String] = []
        func finishLine() {
            let text = String(decoding: pendingBytes, as: UTF8.self)
                + (truncatedLine ? " … [truncated]" : "")
            pendingBytes.removeAll(keepingCapacity: true)
            truncatedLine = false
            if !shouldIgnore(text) { lines.append(text) }
        }

        // Yield between batches even when a producer writes continuously.
        for _ in 0..<16 {
            let count = bytes.withUnsafeMutableBytes { (buffer: UnsafeMutableRawBufferPointer) -> Int in
                guard let base = buffer.baseAddress else { return 0 }
                return Darwin.read(input, base, buffer.count)
            }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { break }
            for byte in bytes.prefix(count) {
                if byte == 10 {
                    finishLine()
                } else if pendingBytes.count < 65536 {
                    pendingBytes.append(byte)
                } else {
                    truncatedLine = true
                }
            }
        }
        if finishing && !pendingBytes.isEmpty { finishLine() }
        guard !lines.isEmpty else { return }
        let batch = lines
        DispatchQueue.main.async {
            self.logs.append(contentsOf: batch)
            self.trimRows()
            self.beginGroup()
        }
        appendToFile(batch)
        for line in batch { forward(line) }
    }

    private func emit(_ message: String) {
        guard !shouldIgnore(message) else { return }
        captureQueue.async { self.forward(message) }
    }

    private func forward(_ message: String) {
        guard ogstdout >= 0 else { return }
        Data((message + "\n").utf8).withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let n = Darwin.write(ogstdout, base.advanced(by: offset), buffer.count - offset)
                if n < 0 && errno == EINTR { continue }
                guard n > 0 else { return }
                offset += n
            }
        }
    }

    private func shouldIgnore(_ message: String) -> Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return true
        }
        if isGarbageLine(trimmed) {
            return true
        }
        for fragment in ignoredLogSubstrings {
            if message.contains(fragment) {
                return true
            }
        }
        return false
    }

    private func isGarbageLine(_ line: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "0123456789-+|*.:(){}[]/\\_ \t")
        if line.unicodeScalars.allSatisfy({ allowed.contains($0) }) {
            return true
        }
        if line == ")}" || line == ")}," || line == ")}))" {
            return true
        }
        return false
    }

    private func closeFile() {
        defer { fileHandle = nil }
        do { try fileHandle?.close() }
        catch { reportFileError(error) }
    }

    private func reportFileError(_ error: Error) {
        writeFailed = true
        let message = error.localizedDescription
        DispatchQueue.main.async {
            if self.fileError != message { self.fileError = message }
        }
    }

    private func markFileReady() {
        writeFailed = false
        DispatchQueue.main.async { self.fileError = nil }
    }

    private func resetFile(_ contents: Data) {
        closeFile()
        do {
            guard let url = logURL else { throw CocoaError(.fileNoSuchFile) }
            try contents.write(to: url, options: .atomic)
            self.markFileReady()
        } catch { reportFileError(error) }
    }

    func retryFile() {
        guard retryGate.wait(timeout: .now()) == .success else { return }
        fileQueue.async {
            defer { self.retryGate.signal() }
            do {
                guard let url = self.logURL else { throw CocoaError(.fileNoSuchFile) }
                if !FileManager.default.fileExists(atPath: url.path) {
                    try Data().write(to: url, options: .withoutOverwriting)
                }
                self.closeFile()
                let handle = try FileHandle(forWritingTo: url)
                try handle.seekToEnd()
                self.fileHandle = handle
                self.markFileReady()
            } catch { self.reportFileError(error) }
        }
    }

    private func appendToFile(_ lines: [String]) {
        let filtered = lines.filter { !shouldIgnore($0) }
        guard !filtered.isEmpty else { return }
        fileQueue.async {
            do {
                guard let url = self.logURL else { throw CocoaError(.fileNoSuchFile) }
                if self.fileHandle == nil {
                    let handle = try FileHandle(forWritingTo: url)
                    try handle.seekToEnd()
                    self.fileHandle = handle
                }
                let data = Data((filtered.joined(separator: "\n") + "\n").utf8)
                try self.fileHandle?.write(contentsOf: data)
                if self.writeFailed { self.markFileReady() }
            } catch {
                self.closeFile()
                self.reportFileError(error)
            }
        }
    }

    #if LOGGER_REGRESSION_TESTS
    func waitForWrites() {
        captureQueue.sync {}
        fileQueue.sync {}
    }
    #endif
}
