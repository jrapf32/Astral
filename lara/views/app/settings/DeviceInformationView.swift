import Darwin
import Foundation
import SwiftUI
import UIKit

struct DeviceInformationView: View {
    @Environment(\.scenePhase) private var phase
    @State private var storage: DeviceStorage?
    @State private var storageFailed = false
    @State private var model = "—"
    @State private var build = "—"

    var body: some View {
        List {
            Section("Hardware") {
                value("Device", UIDevice.current.model)
                value("Model identifier", model)
                value("Memory", ByteCountFormatter.string(
                    fromByteCount: Int64(clamping: ProcessInfo.processInfo.physicalMemory),
                    countStyle: .memory))
                value("CPU cores", String(ProcessInfo.processInfo.processorCount))
            }
            Section("Software") {
                value(UIDevice.current.systemName, UIDevice.current.systemVersion)
                value("Build", build)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    value("Uptime", uptime).monospacedDigit()
                }
            }
            Section {
                if let storage {
                    ProgressView(value: storage.usedFraction)
                        .accessibilityLabel("Storage used")
                    value("Capacity", storage.size(storage.total))
                    value("Available", storage.size(storage.free))
                } else if storageFailed {
                    Text("Storage information unavailable. Pull down to retry.")
                        .foregroundStyle(.secondary)
                } else {
                    ProgressView("Reading storage…")
                }
            } header: {
                Text("Storage")
            } footer: {
                Text("Shows the storage volume available to Astral. Pull down to refresh.")
            }
        }
        .astralSurface()
        .navigationTitle("Device Information")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: phase) {
            guard phase == .active else { return }
            model = systemValue("hw.machine")
            build = systemValue("kern.osversion")
            await refreshStorage()
        }
        .refreshable { await refreshStorage() }
    }

    private func value(_ title: String, _ text: String) -> some View {
        LabeledContent(title) {
            Text(verbatim: text).textSelection(.enabled)
        }
    }

    private var uptime: String {
        let seconds = Int(ProcessInfo.processInfo.systemUptime)
        return String(format: "%ldd %02ld:%02ld:%02ld", seconds / 86400,
                      (seconds / 3600) % 24, (seconds / 60) % 60, seconds % 60)
    }

    private func systemValue(_ key: String) -> String {
        var size = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0,
              size > 0, size <= 4096 else { return "Unavailable" }
        var bytes = [UInt8](repeating: 0, count: size)
        let result = bytes.withUnsafeMutableBytes { buffer in
            sysctlbyname(key, buffer.baseAddress, &size, nil, 0)
        }
        guard result == 0, bytes.first != 0 else { return "Unavailable" }
        return String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
    }

    @MainActor private func refreshStorage() async {
        let snapshot = await Task.detached(priority: .utility) { DeviceStorage.read() }.value
        guard !Task.isCancelled else { return }
        storageFailed = snapshot == nil
        storage = snapshot
    }
}

private struct DeviceStorage: Sendable {
    let total: Int64
    let free: Int64
    var usedFraction: Double { Double(total - free) / Double(total) }

    func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .decimal)
    }

    nonisolated static func read() -> DeviceStorage? {
        guard let stats = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory()),
              let total = (stats[.systemSize] as? NSNumber)?.int64Value, total > 0,
              let free = (stats[.systemFreeSize] as? NSNumber)?.int64Value,
              (0...total).contains(free) else { return nil }
        return DeviceStorage(total: total, free: free)
    }
}

struct AstralDeviceSummary: View {
    @AppStorage("astral.accent") private var accent = "Violet"
    @Environment(\.scenePhase) private var phase
    @State private var storage: DeviceStorage?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image("AppIconPreview")
                    .resizable()
                    .frame(width: 58, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(UIDevice.current.model).font(.title2.bold().width(.expanded))
                    Text("\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.82))
                }
            }
            HStack(spacing: 16) {
                Label("\(ProcessInfo.processInfo.processorCount) cores", systemImage: "cpu")
                Label(ByteCountFormatter.string(fromByteCount: Int64(clamping: ProcessInfo.processInfo.physicalMemory), countStyle: .memory), systemImage: "memorychip")
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(.white.opacity(0.9))
            if let storage {
                VStack(alignment: .leading, spacing: 7) {
                    ProgressView(value: storage.usedFraction)
                        .tint(AstralPalette.color(accent))
                        .accessibilityLabel("Storage used")
                    Text("\(storage.size(storage.free)) free of \(storage.size(storage.total))")
                        .font(.footnote.monospacedDigit())
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 10)
        .task(id: phase) {
            guard phase == .active else { return }
            let value = await Task.detached(priority: .utility) { DeviceStorage.read() }.value
            if !Task.isCancelled { storage = value }
        }
    }
}
