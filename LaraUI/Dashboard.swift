import SwiftUI
import Charts
import Darwin

private struct Reading: Identifiable {
    let id = Date()
    let cpu: Double
    let memory: Double
}

private struct UsageGraphs: View {
    @Environment(\.scenePhase) private var phase
    @State private var samples: [Reading] = []

    private func cpuTime() -> Double? {
        var usage = rusage()
        guard getrusage(0, &usage) == 0 else { return nil }
        let seconds = usage.ru_utime.tv_sec + usage.ru_stime.tv_sec
        let fraction = usage.ru_utime.tv_usec + usage.ru_stime.tv_usec
        return Double(seconds) + Double(fraction) / 1_000_000
    }

    private func resident() -> Double? {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<integer_t>.size)
        let status = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? Double(info.resident_size) / 1_048_576 : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            graph("CPU", "%", .blue, \.cpu)
            Divider()
            graph("Resident memory", " MiB", .teal, \.memory)
        }
        .padding(.vertical, 6)
        .task(id: phase) {
            guard phase == .active, var previous = cpuTime() else { return }
            var time = ProcessInfo.processInfo.systemUptime
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                let now = ProcessInfo.processInfo.systemUptime
                guard let current = cpuTime(), let memory = resident(), now > time else { continue }
                let cpu = max(0, (current - previous) * 100 / (now - time))
                samples.append(Reading(cpu: cpu, memory: memory))
                if samples.count > 30 { samples.removeFirst() }
                time = now
                previous = current
            }
        }
    }

    private func graph(_ label: String, _ unit: String, _ color: Color, _ field: KeyPath<Reading, Double>) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Text(label).font(.subheadline)
                Spacer()
                Text(samples.last.map { String(format: "%.1f", $0[keyPath: field]) + unit } ?? "Sampling…")
                    .monospacedDigit().font(.subheadline.bold())
            }
            Chart(samples) { point in
                AreaMark(x: .value("Time", point.id), y: .value(label, point[keyPath: field]))
                    .foregroundStyle(.linearGradient(colors: [color.opacity(0.25), .clear], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Time", point.id), y: .value(label, point[keyPath: field]))
                    .foregroundStyle(color)
            }
            .chartXAxis(.hidden).chartYAxis(.hidden).frame(height: 48)
        }
    }
}

struct Dashboard: View {
    @EnvironmentObject private var studio: Studio
    @State private var expanded = false
    @State private var storage: DeviceStorage?
    @State private var machine = ""
    @Environment(\.scenePhase) private var phase

    var body: some View {
        List {
            Section {
                NavigationLink(value: Screen.device) {
                    VStack(alignment: .leading, spacing: 14) {
                        Label("THIS DEVICE", systemImage: UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone")
                            .font(.caption.bold()).tracking(1.1)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(machine.isEmpty ? UIDevice.current.model : machine).font(.title2.bold())
                            Text(UIDevice.current.systemName + " " + UIDevice.current.systemVersion)
                                .font(.subheadline)
                        }
                        if let disk = storage {
                            ProgressView(value: disk.usedFraction).tint(.white)
                            Text("\(disk.size(disk.free)) free of \(disk.size(disk.total))").font(.footnote)
                        }
                    }
                    .padding(.vertical, 10).foregroundStyle(.white)
                }
                .listRowBackground(studio.config.accent.wash.background(.black))
            }
            Section {
                NavigationLink(value: Screen.run) {
                    Label("Run Exploit", systemImage: Screen.run.symbol)
                        .font(.headline).badge("Preview")
                }
            }
            Pins()
            Section {
                UsageGraphs()
                StudioLink(screen: .diagnostics)
            } header: { Text("Lara activity") } footer: {
                Text("Samples every 2 seconds. CPU shows 100% per fully used core.")
            }
            if !studio.recent.isEmpty {
                Section("Recently used") {
                    ForEach(studio.recent) { StudioLink(screen: $0) }
                }
            }
            Section {
                DisclosureGroup("Activity log", isExpanded: $expanded) {
                    if expanded { EventRows() }
                }
            }
        }
        .task(id: phase) {
            guard phase == .active else { return }
            let identifier = DeviceInformationView.systemValue("hw.machine")
            let models = ["iPhone18,2": "iPhone 17 Pro Max", "iPhone18,1": "iPhone 17 Pro",
                          "iPhone17,1": "iPhone 16 Pro", "iPhone17,2": "iPhone 16 Pro Max"]
            machine = models[identifier] ?? identifier
            storage = await Task.detached(priority: .utility) { DeviceStorage.read() }.value
        }
    }
}

struct EventRows: View {
    @EnvironmentObject private var studio: Studio
    @State private var filter = "All"
    var body: some View {
        Picker("Severity", selection: $filter) {
            Text("All").tag("All")
            ForEach(Level.allCases, id: \.rawValue) { Text($0.rawValue).tag($0.rawValue) }
        }.pickerStyle(.segmented)
        let visible = studio.events.filter { filter == "All" || $0.level.rawValue == filter }
        if visible.isEmpty { Text("No matching events").foregroundStyle(.secondary) }
        ForEach(visible) { event in
            HStack {
                Image(systemName: event.level == .info ? "info.circle" : "exclamationmark.triangle.fill")
                    .foregroundStyle(event.level == .info ? Color.blue : event.level == .warning ? .orange : .red)
                    .accessibilityLabel(event.level.rawValue)
                Text(event.text).font(.subheadline)
                Spacer()
                Text(event.date, style: .time).font(.caption).foregroundStyle(.secondary)
            }
        }
        Button("Copy visible events") {
            UIPasteboard.general.string = visible.map { "[\($0.level.rawValue)] \($0.text)" }.joined(separator: "\n")
            if studio.config.copyFeedback { studio.feedback() }
        }.disabled(visible.isEmpty)
        Button("Clear activity", role: .destructive) { studio.events.removeAll() }
    }
}
