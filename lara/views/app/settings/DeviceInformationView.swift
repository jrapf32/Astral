import Darwin
import Foundation
import SwiftUI
import UIKit
import Combine

struct DeviceInformationView: View {
    @Environment(\.scenePhase) private var phase
    @State private var storage: DeviceStorage?
    @State private var storageFailed = false
    @State private var model = "—"
    @State private var build = "—"

    var body: some View {
        List {
            Section("Hardware") {
                value("Device", AstralModel.name(model))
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
            model = Self.systemValue("hw.machine")
            build = Self.systemValue("kern.osversion")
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

    fileprivate static func systemValue(_ key: String) -> String {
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

private enum AstralModel {
    static let models: [String: String] = {
        var names: [String: String] = [:]
        let groups: [(String, String)] = [
            ("10,1 10,4", "8"), ("10,2 10,5", "8 Plus"), ("10,3 10,6", "X"),
            ("11,2", "XS"), ("11,4 11,6", "XS Max"), ("11,8", "XR"),
            ("12,1", "11"), ("12,3", "11 Pro"), ("12,5", "11 Pro Max"), ("12,8", "SE (2nd generation)"),
            ("13,1", "12 mini"), ("13,2", "12"), ("13,3", "12 Pro"), ("13,4", "12 Pro Max"),
            ("14,4", "13 mini"), ("14,5", "13"), ("14,2", "13 Pro"), ("14,3", "13 Pro Max"),
            ("14,6", "SE (3rd generation)"), ("14,7", "14"), ("14,8", "14 Plus"),
            ("15,2", "14 Pro"), ("15,3", "14 Pro Max"), ("15,4", "15"), ("15,5", "15 Plus"),
            ("16,1", "15 Pro"), ("16,2", "15 Pro Max"), ("17,3", "16"), ("17,4", "16 Plus"),
            ("17,1", "16 Pro"), ("17,2", "16 Pro Max"), ("17,5", "16e"), ("18,3", "17"),
            ("18,1", "17 Pro"), ("18,2", "17 Pro Max"), ("18,4", "Air"), ("18,5", "17e"),
            ("19,2", "18 Pro"), ("19,3 19,7", "18 Pro Max"), ("19,4", "Duo")
        ]
        for (ids, name) in groups {
            for id in ids.split(separator: " ") { names["iPhone\(id)"] = "iPhone \(name)" }
        }
        return names
    }()

    @MainActor static func name(_ id: String) -> String {
        if let known = models[id] { return known }
        if id.hasPrefix("iPad") || id.hasPrefix("iPhone") { return id }
        return UIDevice.current.model
    }
}

struct AstralDeviceSummary: View {
    let expanded: Bool
    let notify: (String) -> Void
    @AppStorage("astral.accent") private var accent = "Violet"
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var storage: DeviceStorage?
    @State private var storageFailed = false
    @State private var machine = ""
    @State private var level: Float = -1
    @State private var battery: UIDevice.BatteryState = .unknown
    @State private var ownsMonitor = false

    private var tint: Color { AstralPalette.color(accent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 13) {
                AstralStarGlow(color: tint, animated: phase == .active && !reduceMotion)
                VStack(alignment: .leading, spacing: 4) {
                    Text(AstralModel.name(machine)).font(.headline).fixedSize(horizontal: false, vertical: true)
                    Text("\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.82))
                }
            }
            if expanded {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 118), alignment: .leading)], alignment: .leading, spacing: 12) {
                    Label("\(ProcessInfo.processInfo.processorCount) cores", systemImage: "cpu")
                    Label(ByteCountFormatter.string(fromByteCount: Int64(clamping: ProcessInfo.processInfo.physicalMemory), countStyle: .memory), systemImage: "memorychip")
                    Label(batteryText, systemImage: batteryIcon)
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        Label(uptime, systemImage: "clock")
                            .accessibilityLabel(Text("Uptime \(uptime)"))
                    }
                }
                .font(.footnote.monospacedDigit().weight(.medium))
                if let storage {
                    storageMeter(storage)
                } else if storageFailed {
                    Text("Storage unavailable").font(.footnote)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.vertical, 10)
        .onDisappear { stopMonitoring() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in
            if phase == .active && expanded { level = UIDevice.current.batteryLevel }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in
            guard phase == .active, expanded, UIDevice.current.isBatteryMonitoringEnabled else { return }
            let next = UIDevice.current.batteryState
            if battery != .unknown && next != battery && next != .unknown {
                notify(next == .charging ? "Charging started" : next == .full ? "Battery fully charged" : "Running on battery")
            }
            battery = next
            level = UIDevice.current.batteryLevel
        }
        .task(id: phase == .active && expanded) {
            machine = DeviceInformationView.systemValue("hw.machine")
            guard phase == .active, expanded else { stopMonitoring(); return }
            let device = UIDevice.current
            if !device.isBatteryMonitoringEnabled {
                ownsMonitor = true
                device.isBatteryMonitoringEnabled = true
            }
            level = device.batteryLevel
            battery = device.batteryState
            let value = await Task.detached(priority: .utility) { DeviceStorage.read() }.value
            guard !Task.isCancelled else { return }
            storage = value
            storageFailed = value == nil
        }
    }

    private func stopMonitoring() {
        battery = .unknown
        if ownsMonitor {
            ownsMonitor = false
            UIDevice.current.isBatteryMonitoringEnabled = false
        }
    }

    private var batteryText: String {
        let percent = level >= 0 ? "\(Int((level * 100).rounded()))%" : "Battery unavailable"
        switch battery {
        case .charging: return "\(percent) · Charging"
        case .full: return "\(percent) · Full"
        case .unplugged: return "\(percent) · Unplugged"
        default: return percent
        }
    }

    private var batteryIcon: String {
        if battery == .charging { return "battery.100.bolt" }
        if level < 0 { return "battery.0" }
        return "battery.\(Int((level * 4).rounded()) * 25)"
    }

    private var uptime: String {
        let minutes = Int(ProcessInfo.processInfo.systemUptime) / 60
        let days = minutes / 1440
        return "Up " + (days > 0 ? "\(days)d " : "") + "\(minutes / 60 % 24)h \(minutes % 60)m"
    }

    private func storageMeter(_ disk: DeviceStorage) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.35))
                    Rectangle().fill(tint).frame(width: max(0, proxy.size.width) * CGFloat(disk.usedFraction))
                }
                .clipShape(Capsule())
            }
            .frame(height: 7)
            ViewThatFits(in: .horizontal) {
                HStack { usageLabels(disk) }.fixedSize()
                VStack(alignment: .leading) { usageLabels(disk) }
            }
            .font(.caption.monospacedDigit())
            Text("\(disk.size(disk.total)) total").font(.caption).foregroundStyle(.white.opacity(0.75))
        }
    }

    @ViewBuilder private func usageLabels(_ disk: DeviceStorage) -> some View {
        HStack(spacing: 5) {
            Circle().fill(tint).frame(width: 8, height: 8)
            Text("\(disk.size(disk.total - disk.free)) used")
        }
        HStack(spacing: 5) {
            Circle().fill(.white.opacity(0.55)).frame(width: 8, height: 8)
            Text("\(disk.size(disk.free)) free")
        }
    }
}

private struct AstralStarGlow: View {
    let color: Color
    let animated: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !animated)) { context in
            let wave = animated ? (sin(context.date.timeIntervalSinceReferenceDate * 1.5) + 1) / 2 : 0.35
            Image("AppIconPreview")
                .resizable()
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: color.opacity(0.28 + wave * 0.42), radius: CGFloat(5 + wave * 8))
                .scaleEffect(CGFloat(1 + wave * 0.035))
        }
        .accessibilityHidden(true)
    }
}
