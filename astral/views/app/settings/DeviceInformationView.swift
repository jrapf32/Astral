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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let expanded: Bool
    let notify: (String) -> Void
    @AppStorage("astral.accent") private var accent = "Violet"
    @Environment(\.scenePhase) private var phase
    @State private var storage: DeviceStorage?
    @State private var storageFailed = false
    @State private var machine = ""
    @State private var level: Float = -1
    @State private var battery: UIDevice.BatteryState = .unknown
    @State private var ownsMonitor = false

    private var tint: Color { AstralPalette.color(accent) }

    var body: some View {
        VStack(alignment: .leading, spacing: expanded ? 14 : 0) {
            HStack(spacing: 12) {
                AstralStarGlow(color: tint, animated: phase == .active && !reduceMotion)
                VStack(alignment: .leading, spacing: 2) {
                    Text(AstralModel.name(machine))
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if expanded, let storage {
                    Text("\(Int((storage.usedFraction * 100).rounded()))% used")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
                        .accessibilityLabel(Text("\(Int((storage.usedFraction * 100).rounded())) percent storage used"))
                }
            }

            if expanded {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8),
                                    GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    metric("CPU", "\(ProcessInfo.processInfo.processorCount) cores", "cpu")
                    metric("Memory", ByteCountFormatter.string(
                        fromByteCount: Int64(clamping: ProcessInfo.processInfo.physicalMemory),
                        countStyle: .memory), "memorychip")
                    metric("Battery", batteryText, batteryIcon)
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        metric("Uptime", uptime, "clock")
                            .accessibilityLabel(Text("Uptime \(uptime)"))
                    }
                }
                if let storage {
                    storageMeter(storage)
                } else if storageFailed {
                    Text("Storage unavailable")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 12)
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

    private func metric(_ title: String, _ value: String, _ symbol: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.footnote.weight(.semibold).monospacedDigit())
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(uiColor: .tertiarySystemFill),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func stopMonitoring() {
        battery = .unknown
        if ownsMonitor {
            ownsMonitor = false
            UIDevice.current.isBatteryMonitoringEnabled = false
        }
    }

    private var batteryText: String {
        let percent = level >= 0 ? "\(Int((level * 100).rounded()))%" : "Unavailable"
        switch battery {
        case .charging: return "\(percent) · Charging"
        case .full: return "\(percent) · Full"
        case .unplugged: return "\(percent) · On battery"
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
        VStack(alignment: .leading, spacing: 7) {
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(uiColor: .quaternarySystemFill))
                    Capsule()
                        .fill(tint.opacity(0.85))
                        .frame(width: max(0, proxy.size.width) * CGFloat(min(1, max(0, disk.usedFraction))))
                }
            }
            .frame(height: 7)
            .accessibilityHidden(true)
            HStack(spacing: 12) {
                Label("\(disk.size(disk.total - disk.free)) used", systemImage: "circle.fill")
                    .foregroundStyle(tint)
                Label("\(disk.size(disk.free)) free", systemImage: "circle.fill")
                    .foregroundStyle(.secondary)
                    .symbolRenderingMode(.hierarchical)
                Spacer(minLength: 0)
                Text("\(disk.size(disk.total)) total")
                    .foregroundStyle(.secondary)
            }
            .font(.caption2.monospacedDigit())
            .labelStyle(.titleAndIcon)
        }
    }
}

// Read aggregate CPU counters only. The host send right is released after each sample.
private enum AstralCounters {
    struct Snapshot: Sendable {
        let ticks: [UInt64]?
    }

    nonisolated static func read() -> Snapshot {
        // Terminus temporarily redirects the host_statistics HOST_CPU_LOAD_INFO
        // cache while using the ANE bulk carrier. Read per-processor counters
        // through host_processor_info instead so this UI sampler cannot race
        // with that redirection and make the kernel copy from a transient
        // pointer.
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        var processorCount: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        let result = host_processor_info(host, PROCESSOR_CPU_LOAD_INFO,
                                         &processorCount, &info, &infoCount)
        guard result == KERN_SUCCESS, let info else {
            return Snapshot(ticks: nil)
        }
        defer {
            let size = vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }
        let stride = Int(CPU_STATE_MAX)
        guard processorCount > 0, Int(infoCount) >= Int(processorCount) * stride else {
            return Snapshot(ticks: nil)
        }
        var totals: [UInt64] = [0, 0, 0, 0]
        for cpu in 0..<Int(processorCount) {
            let base = cpu * stride
            for state in 0..<Int(CPU_STATE_MAX) {
                totals[state] &+= UInt64(UInt32(bitPattern: info[base + state]))
            }
        }
        return Snapshot(ticks: totals)
    }

    static func utilization(_ previous: [UInt64]?, _ next: [UInt64]?) -> Double? {
        guard let previous, let next, previous.count == 4, next.count == 4 else { return nil }
        let deltas = zip(previous, next).map { Double($0.1 &- $0.0) }
        let total = deltas.reduce(0, +)
        guard total > 0 else { return nil }
        return 1 - deltas[Int(CPU_STATE_IDLE)] / total
    }
}

struct AstralPerformanceView: View {
    @Environment(\.scenePhase) private var phase
    @AppStorage("astral.accent") private var accent = "Violet"
    @State private var cpu: [Double?] = []
    private static let samples = 60

    var body: some View {
        let tint = AstralPalette.color(accent)
        let latest = cpu.last ?? nil
        let label = latest.map { "\(Int(($0 * 100).rounded()))%" }
            ?? (cpu.count < 2 ? "Reading…" : "Unavailable")
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label("CPU usage", systemImage: "cpu")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(label)
                    .font(.title3.monospacedDigit().weight(.semibold))
            }
            Canvas { context, size in
                let inset: CGFloat = 4
                let graphHeight = size.height - inset * 2
                for fraction in [0.25, 0.5, 0.75] {
                    let y = inset + CGFloat(fraction) * graphHeight
                    var guide = Path()
                    guide.move(to: CGPoint(x: 0, y: y))
                    guide.addLine(to: CGPoint(x: size.width, y: y))
                    context.stroke(guide, with: .color(.secondary.opacity(0.12)), lineWidth: 0.5)
                }
                var line = Path()
                var area = Path()
                var connected = false
                var firstPoint = CGPoint.zero
                var lastPoint = CGPoint.zero
                for (index, value) in cpu.enumerated() {
                    guard let value else { connected = false; continue }
                    let x = (size.width) * CGFloat(60 - cpu.count + index) / 59
                    let y = inset + graphHeight * CGFloat(1 - min(1, max(0, value)))
                    let point = CGPoint(x: x, y: y)
                    if connected {
                        line.addLine(to: point)
                        area.addLine(to: point)
                    } else {
                        line.move(to: point)
                        area.move(to: CGPoint(x: x, y: size.height - inset))
                        area.addLine(to: point)
                        firstPoint = point
                        connected = true
                    }
                    lastPoint = point
                }
                if connected && lastPoint != firstPoint {
                    area.addLine(to: CGPoint(x: lastPoint.x, y: size.height - inset))
                    area.closeSubpath()
                    context.fill(area, with: .color(tint.opacity(0.14)))
                }
                context.stroke(line, with: .color(tint),
                               style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                if connected {
                    context.fill(Path(ellipseIn: CGRect(x: lastPoint.x - 3.5, y: lastPoint.y - 3.5,
                                                        width: 7, height: 7)),
                                 with: .color(tint))
                }
            }
            .frame(height: 72)
            Text("Last 60 seconds of device CPU activity.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("CPU usage"))
        .accessibilityValue(Text(label))
        .task(id: phase) {
            guard phase == .active else { return }
            cpu.removeAll()
            var previous: [UInt64]?
            while !Task.isCancelled {
                let sample = await Task.detached(priority: .utility) { AstralCounters.read() }.value
                guard !Task.isCancelled else { return }
                cpu.append(AstralCounters.utilization(previous, sample.ticks))
                previous = sample.ticks
                if cpu.count > Self.samples { cpu.removeFirst() }
                do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
            }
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
