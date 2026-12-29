//
//  LogsView.swift
//  lara
//
//  Created by lunginspector on 5/3/26.
//

import SwiftUI

struct LogsView: View {
    @ObservedObject var logger: Logger

    @StateObject private var copy = LogCopy()
    @AppStorage("loggerNoBS") private var plain = true
    private static let logsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)
        .first?.appendingPathComponent("lara.log")

    var body: some View {
        NavigationStack {
            List {
                LogStatus(logger: logger)
                let rows = logger.logs
                ForEach(rows.indices, id: \.self) { index in
                    LogRow(row: rows[index], logger: logger, plain: plain, copy: copy)
                        .listRowSeparator(plain ? .hidden : .visible)
                        .listRowInsets(plain ? EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16) : nil)
                }
            }
            .environment(\.defaultMinListRowHeight, plain ? 0 : 44)
            .navigationTitle("Logs")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if let url = Self.logsURL, logger.fileError == nil, !logger.clearing {
                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                    Button { copy.start(logger.logs) } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .accessibilityLabel("Copy all logs")
                    .disabled(copy.busy || logger.logs.isEmpty || logger.clearing)
                    Button(role: .destructive) {
                        copy.cancel()
                        logger.clear()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Clear logs")
                    .disabled(logger.clearing)
                }
            }
        }
        .onDisappear { copy.cancel() }
    }
}

// Only this section observes log traffic. The main screen need not redraw for each line.
struct InlineLogSection: View {
    @ObservedObject var logger: Logger
    @StateObject private var copy = LogCopy()
    @AppStorage("loggerNoBS") private var plain = true

    var body: some View {
        Section {
            LogStatus(logger: logger)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: plain ? 1 : 8) {
                    let rows = logger.logs
                    ForEach(rows.indices, id: \.self) { index in
                        LogRow(row: rows[index], logger: logger, plain: plain, copy: copy)
                            .textSelection(.enabled)
                    }
                }
            }
            .frame(height: 250)
            Button("Copy All") { copy.start(logger.logs) }
                .disabled(copy.busy || logger.logs.isEmpty || logger.clearing)
            Button("Clear", role: .destructive) {
                copy.cancel()
                logger.clear()
            }
            .disabled(logger.clearing)
        } header: {
            HeaderLabel(text: "Logs", icon: "terminal")
        }
        .onDisappear { copy.cancel() }
    }
}

private struct LogStatus: View {
    @ObservedObject var logger: Logger

    var body: some View {
        if logger.clearing {
            ProgressView("Clearing logs…")
        } else if let error = logger.fileError {
            Text("Log file unavailable. You can still copy visible messages. \(error)")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button("Retry file access") { logger.retryFile() }
        }
    }
}

private struct LogRow: View {
    let row: String
    let logger: Logger
    let plain: Bool
    let copy: LogCopy

    var body: some View {
        Text(row)
            .font(.system(size: 13, design: .monospaced))
            .lineSpacing(1)
            .onTapGesture {
                guard !logger.clearing else { return }
                copy.start(plain ? logger.logs : [row], separator: "\n")
            }
    }
}

@MainActor
private final class LogCopy: ObservableObject {
    @Published private(set) var busy = false
    private var job: Task<Void, Never>?

    func start(_ rows: [String], separator: String = "\n\n") {
        guard !busy, !rows.isEmpty else { return }
        busy = true
        job = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) { () -> String? in
                var result = ""
                for (index, row) in rows.enumerated() {
                    guard !Task.isCancelled else { return nil }
                    if index > 0 { result += separator }
                    result += row
                }
                return result
            }
            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let self, !Task.isCancelled else { return }
            self.busy = false
            self.job = nil
            if let result {
                UIPasteboard.general.string = result
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    func cancel() {
        job?.cancel()
        job = nil
        busy = false
    }
}
