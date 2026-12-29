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
import SwiftUI

let globallogger = Logger()

#if compiler(>=6.2)
nonisolated
#endif
class Logger: ObservableObject {
    @Published var logs: [String] = []

    private var lastmessage: String?
    private var repeatCount = 0
    private var lastwasdivider = false
    private var pendingdivider = false
    private let captureQueue = DispatchQueue(label: "lara.console.capture")
    private var reader: DispatchSourceRead?
    private var pendingBytes: [UInt8] = []
    private var truncatedLine = false
    private var ogstdout: Int32 = -1
    private var ogstderr: Int32 = -1
    // Keep the descriptor valid for the entire write, including partial writes.
    private let fileLock = NSLock()
    private var logfileurl: URL?
    private var logfilehandle: FileHandle?
    private var dividersDisabled: Bool {
        (UserDefaults.standard.object(forKey: "loggerNoBS") as? Bool) ?? true
    }
    private let ignoredlogsubstrings = [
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

    init() {
        setuplogfile()
    }

    // Call these helpers from the main queue with the rest of the display update.
    private func beginGroup() {
        lastwasdivider = true
        pendingdivider = false
        lastmessage = nil
        repeatCount = 0
    }

    private func trimRows() {
        if logs.count > 4000 {
            logs.removeFirst(logs.count - 4000)
        }
    }

    func log(_ message: String) {
        DispatchQueue.main.async {
            let grouped = !self.dividersDisabled
            if grouped && self.pendingdivider {
                self.beginGroup()
            }
            self.pendingdivider = false

            if message == self.lastmessage, let index = self.logs.indices.last {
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
                if grouped && !self.lastwasdivider, let index = self.logs.indices.last {
                    self.logs[index] += "\n" + message
                } else {
                    self.logs.append(message)
                    self.trimRows()
                }
                self.lastmessage = message
            }
            self.lastwasdivider = false
        }

        appendtofile([message])
        emit(message)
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
            self.logs.append(message)
            self.trimRows()
            self.lastwasdivider = false
            self.pendingdivider = true
        }
    }

    func flushdivider() {
        if dividersDisabled { return }
        DispatchQueue.main.async {
            if self.pendingdivider { self.beginGroup() }
        }
    }

    func clear() {
        DispatchQueue.main.async {
            self.logs.removeAll()
            self.lastwasdivider = false
            self.pendingdivider = false
            self.lastmessage = nil
            self.repeatCount = 0
        }
        fileLock.lock()
        defer { fileLock.unlock() }
        if let url = logfileurl {
            try? logfilehandle?.close()
            try? "".write(to: url, atomically: true, encoding: .utf8)
            logfilehandle = try? FileHandle(forWritingTo: url)
            if let fd = logfilehandle?.fileDescriptor {
                let flags = fcntl(fd, F_GETFL)
                if flags >= 0 { _ = fcntl(fd, F_SETFL, flags | O_APPEND) }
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
            reopenlogfileondemand()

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

            fileLock.lock()
            defer { fileLock.unlock() }
            try? logfilehandle?.synchronize()
            try? logfilehandle?.close()
            logfilehandle = nil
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
            if !shouldignore(text) { lines.append(text) }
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
        appendtofile(batch)
        for line in batch { forward(line) }
    }

    private func emit(_ message: String) {
        guard !shouldignore(message) else { return }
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

    private func shouldignore(_ message: String) -> Bool {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return true
        }
        if isgarbageline(trimmed) {
            return true
        }
        for fragment in ignoredlogsubstrings {
            if message.contains(fragment) {
                return true
            }
        }
        return false
    }

    private func isgarbageline(_ line: String) -> Bool {
        let allowed = CharacterSet(charactersIn: "0123456789-+|*.:(){}[]/\\_ \t")
        if line.unicodeScalars.allSatisfy({ allowed.contains($0) }) {
            return true
        }
        if line == ")}" || line == ")}," || line == ")}))" {
            return true
        }
        return false
    }

    private func setuplogfile() {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let url = docs.appendingPathComponent("lara.log")
        logfileurl = url
        
        if FileManager.default.fileExists(atPath: url.path) {
            try? FileManager.default.removeItem(at: url)
        }
        
        FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [
            FileAttributeKey.protectionKey: FileProtectionType.none
        ])
        
        logfilehandle = try? FileHandle(forWritingTo: url)
        try? logfilehandle?.seekToEnd()
        if let fd = logfilehandle?.fileDescriptor {
            let flags = fcntl(fd, F_GETFL)
            if flags >= 0 { _ = fcntl(fd, F_SETFL, flags | O_APPEND) }
        }
        
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let separator = "lara started: \(formatter.string(from: Date()))"
        self.logs = [separator]
        self.lastwasdivider = true
        
        if let data = (separator + "\n").data(using: .utf8) {
            try? logfilehandle?.write(contentsOf: data)
            try? logfilehandle?.synchronize()
        }
    }

    private func reopenlogfileondemand() {
        fileLock.lock()
        defer { fileLock.unlock() }
        if logfilehandle != nil { return }
        guard let url = logfileurl else { return }
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [
                FileAttributeKey.protectionKey: FileProtectionType.none
            ])
        }
        logfilehandle = try? FileHandle(forWritingTo: url)
        try? logfilehandle?.seekToEnd()
        if let fd = logfilehandle?.fileDescriptor {
            let flags = fcntl(fd, F_GETFL)
            if flags >= 0 { _ = fcntl(fd, F_SETFL, flags | O_APPEND) }
        }
    }

    private func appendtofile(_ lines: [String]) {
        let filtered = lines.filter { !shouldignore($0) }
        guard !filtered.isEmpty else { return }
        let text = filtered.joined(separator: "\n") + "\n"
        if let data = text.data(using: .utf8) {
            fileLock.lock()
            defer { fileLock.unlock() }
            guard let handle = logfilehandle else { return }
            let fd = handle.fileDescriptor
            data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                var off = 0
                while off < raw.count {
                    let n = Darwin.write(fd, base.advanced(by: off), raw.count - off)
                    if n < 0 && errno == EINTR { continue }
                    if n <= 0 { break }
                    off += n
                }
            }
        }
    }
}
