//
//  ContentView.swift
//  lara
//
//  Created by ruter on 23.03.26.
//

import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var confirmPanic = false
    @Environment(\.colorScheme) private var scheme
    @AppStorage("astral.accent") private var homeAccent = "Violet"
    private var homeTint: Color { AstralPalette.color(homeAccent) }
    @EnvironmentObject private var mgr: laramgr
    @AppStorage("selectedMethod") private var selectedmethod: method = .hybrid
    @AppStorage("logsdisplaymode") private var selectedlogsdisplaymode: logsdisplaymode = .toolbar

    @AppStorage("astral.home.performance") private var performanceExpanded = true
    @AppStorage("astral.home.device") private var deviceExpanded = true
    @AppStorage("astral.home.storage") private var storageExpanded = false
    @AppStorage("astral.home.shortcuts") private var shortcutsExpanded = true
    @State private var dashboardNotice: AstralDashboardNotice?

    @State private var showSettings: Bool = false
    @State private var dlingkcache: Bool = false
    @State private var initializing: Bool = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        DeviceInformationView()
                    } label: {
                        AstralDeviceSummary(expanded: deviceExpanded) { text in
                            dashboardNotice = AstralDashboardNotice(text: text)
                        }
                    }
                    .listRowBackground(AstralCardBackground())
                } header: {
                    VStack(spacing: 0) {
                        AstralUpdateHeader()
                        AstralDashboardHeader(title: "Device", expanded: $deviceExpanded)
                    }
                }

                ExploitSection

                Section {
                    if performanceExpanded {
                        AstralPerformanceView()
                    }
                } header: {
                    AstralDashboardHeader(title: "Live performance", expanded: $performanceExpanded)
                }

                Section {
                    if storageExpanded {
                        AstralStorageBreakdown()
                        NavigationLink {
                            LaraStorageView()
                        } label: {
                            Label("Storage details", systemImage: "internaldrive")
                        }
                    }
                } header: {
                    AstralDashboardHeader(title: "Astral app data", expanded: $storageExpanded)
                }

                Section {
                    if shortcutsExpanded {
                        NavigationLink {
                            AppearanceWorkbench()
                        } label: {
                            AstralRow("Astral Studio", "wand.and.stars",
                                      detail: "Preview and apply a Home Screen layout")
                        }
                        NavigationLink {
                            AstralLibrary()
                        } label: {
                            AstralRow("Saved Layouts", "square.stack.fill",
                                      detail: "Browse your saved presets")
                        }
                    }
                } header: {
                    AstralDashboardHeader(title: "Shortcuts", expanded: $shortcutsExpanded)
                }

                ActionsSection
                DebugSection

                if selectedlogsdisplaymode == .content {
                    InlineLogSection(logger: globallogger)
                }
            }
            .background {
                LinearGradient(colors: [homeTint.opacity(scheme == .dark ? 0.21 : 0.12), .clear, .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
            .astralSurface()
            .navigationTitle("Astral")
            .astralSearch()
            .safeAreaInset(edge: .top, spacing: 0) {
                if let notice = dashboardNotice {
                    AstralDashboardBanner(text: notice.text) { dashboardNotice = nil }
                        .id(notice.id)
                        .task {
                            do { try await Task.sleep(nanoseconds: 4_000_000_000) }
                            catch { return }
                            if dashboardNotice?.id == notice.id { dashboardNotice = nil }
                        }
                }
            }
            .toolbar {
                if selectedlogsdisplaymode == .toolbar {
                    Button(action: {
                        mgr.showLogs = true
                    }) {
                        Image(systemName: "terminal")
                    }
                }
                Button(action: {
                    showSettings = true
                }) {
                    Image(systemName: "gear")
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
        }
    }

    private func initialize() {
        guard !initializing else { return }
        initializing = true
        offsets_init()
        if !mgr.dsready {
            mgr.run { success in
                DispatchQueue.main.async {
                    guard success else {
                        initializing = false
                        return
                    }
                    continueInitialization()
                }
            }
        } else {
            continueInitialization()
        }
    }

    private func continueInitialization() {
        guard mgr.dsready, mgr.hasOffsets else {
            initializing = false
            return
        }
        switch selectedmethod {
        case .hybrid:
            if mgr.vfsready && mgr.sbxready {
                initializing = false
            } else if mgr.vfsready {
                runSandboxEscape()
            } else if mgr.sbxready {
                runVFSInitialization()
            } else {
                mgr.vfsinit { success in
                    DispatchQueue.main.async {
                        guard success else {
                            initializing = false
                            return
                        }
                        runSandboxEscape()
                    }
                }
            }
        case .vfs:
            if mgr.vfsready {
                initializing = false
            } else {
                runVFSInitialization()
            }
        case .sbx:
            if mgr.sbxready {
                initializing = false
            } else {
                runSandboxEscape()
            }
        }
    }

    private func runVFSInitialization() {
        mgr.vfsinit { _ in
            DispatchQueue.main.async { initializing = false }
        }
    }

    private func runSandboxEscape() {
        mgr.sbxescape { _ in
            DispatchQueue.main.async { initializing = false }
        }
    }

    private func fetchKernelcache() {
        guard !dlingkcache else { return }
        dlingkcache = true

        DispatchQueue.global(qos: .userInitiated).async {
            let fetched = fetchkcache()

            if fetched {
                let dlkc = dlkcache()
                DispatchQueue.main.async {
                    mgr.hasOffsets = dlkc
                    dlingkcache = false
                }
                return
            }

            DispatchQueue.main.async {
                mgr.hasOffsets = false
                dlingkcache = false
            }
        }
    }

    private var ExploitSection: some View {
        Section {
            ExploitStatusCard(initializing: initializing,
                              dlingkcache: dlingkcache,
                              onInitialize: initialize,
                              onFetchKernelcache: fetchKernelcache)
        } header: {
            HStack {
                Image(systemName: "bolt.shield.fill").foregroundStyle(homeTint).accessibilityHidden(true)
                Text("Exploit & RemoteCall").font(.headline)
            }
            .textCase(nil)
        }
    }

    private var ActionsSection: some View {
        Section {
            RespringUnavailableNotice()

            Button(role: .destructive, action: {
                confirmPanic = true
            }) {
                Label("Panic", systemImage: "exclamationmark.triangle")
            }
            .alert("Trigger a kernel panic?", isPresented: $confirmPanic) {
                Button("Cancel", role: .cancel) {}
                Button("Trigger Panic", role: .destructive) { mgr.panic() }
            } message: {
                Text("This deliberately crashes the system. Unsaved work may be lost.")
            }

            if isdebugged() {
                Button(action: {
                    exit(0)
                }) {
                    Label("Detach Debugger", systemImage: "ladybug")
                }
            }
        } header: {
            AstralSectionHeader(title: "Actions")
        }
    }

    private var DebugSection: some View {
        Group {
            if weonadebugbuild_pjbweouttahereexclamationmark {
                if mgr.dsready {
                    Section {
                        LabeledContent("kernel_base") {
                            Text(String(format: "0x%llx", mgr.kernbase))
                                .font(.system(.body, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                        LabeledContent("kernel_slide") {
                            Text(String(format: "0x%llx", mgr.kernslide))
                                .font(.system(.body, design: .monospaced))
                                .foregroundColor(.secondary)
                        }
                    } header: {
                        AstralSectionHeader(title: "Debug Only")
                    }
                }
            }
        }
    }
}

#Preview {
    ContentView()
        .environmentObject(laramgr())
}

private struct AstralSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(nil)
    }
}

private struct ExploitStatusCard: View {
    @EnvironmentObject private var mgr: laramgr
    @AppStorage("selectedMethod") private var selectedmethod: method = .hybrid
    @AppStorage("astral.accent") private var accent = "Violet"
    let initializing: Bool
    let dlingkcache: Bool
    let onInitialize: () -> Void
    let onFetchKernelcache: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = true
    @State private var failureDismissed = false
    @State private var copiedLogs = false
    @State private var showInfo = false

    private var accentColor: Color { AstralPalette.color(accent) }

    private var methodReady: Bool {
        switch selectedmethod {
        case .hybrid: return mgr.vfsready && mgr.sbxready
        case .vfs: return mgr.vfsready
        case .sbx: return mgr.sbxready
        }
    }

    private var exploitRunning: Bool {
        initializing || mgr.dsrunning || mgr.vfsrunning || mgr.sbxrunning
    }

    private var kernelFailed: Bool {
        !mgr.dsrunning && mgr.dsattempted && mgr.dsfailed && !mgr.dsready
    }
    private var vfsFailed: Bool {
        !mgr.vfsrunning && mgr.vfsattempted && mgr.vfsfailed && !mgr.vfsready && mgr.dsready
    }
    private var sbxFailed: Bool {
        !mgr.sbxrunning && mgr.sbxattempted && mgr.sbxfailed && !mgr.sbxready && mgr.dsready
    }
    private var exploitFailed: Bool { !exploitRunning && (kernelFailed || vfsFailed || sbxFailed) }
    private var exploitReady: Bool { mgr.dsready && methodReady && !exploitFailed }

    private var exploitColor: Color {
        if exploitFailed { return .red }
        if exploitRunning { return accentColor }
        if exploitReady { return .green }
        if mgr.dsready { return .orange }
        return .secondary
    }

    private var exploitDetail: String {
        if exploitFailed { return "Failed" }
        if exploitRunning {
            return exploitIndeterminate ? "Running" : "Running · \(exploitPercent)%"
        }
        if exploitReady { return "Ready" }
        if mgr.dsready && !mgr.hasOffsets { return "Kernel ready · Fetch kernelcache" }
        if mgr.dsready { return "Kernel ready" }
        return "Idle"
    }

    private var exploitPercent: Int {
        if mgr.dsrunning {
            return Int((min(max(mgr.dsprogress, 0), 1) * 100).rounded())
        }
        if mgr.vfsrunning {
            return Int((min(max(mgr.vfsprogress, 0), 1) * 100).rounded())
        }
        return 0
    }

    private var exploitIndeterminate: Bool {
        mgr.sbxrunning || (initializing && !mgr.dsrunning && !mgr.vfsrunning && !mgr.sbxrunning)
    }

    private var initializeDisabled: Bool {
        initializing || mgr.dsrunning || mgr.vfsrunning || mgr.sbxrunning ||
        isdebugged() || exploitReady || (mgr.dsready && !mgr.hasOffsets)
    }

    private var rcRunning: Bool { mgr.rcrunning }
    private var rcFailed: Bool { !mgr.rcready && mgr.rcfailed && !mgr.rcrunning }

    private var rcColor: Color {
        if rcFailed { return .red }
        if rcRunning { return accentColor }
        if mgr.rcready { return .green }
        return .secondary
    }

    private var rcDetail: String {
        if rcFailed { return "Initialization failed" }
        if rcRunning { return "Connecting…" }
        if mgr.rcready { return "Connected to SpringBoard" }
        return "Idle"
    }

    private var anyFailure: Bool { exploitFailed || rcFailed }

    private var failureHeadline: String {
        if kernelFailed { return "Kernel exploit failed" }
        if vfsFailed { return "VFS initialization failed" }
        if sbxFailed { return "Sandbox escape failed" }
        return "RemoteCall failed"
    }

    private var failureMessage: String {
        if kernelFailed {
            return "The kernel exploit did not complete. Check the logs, then try again."
        }
        if vfsFailed {
            return "The VFS was not initialized. Check the logs, then try again."
        }
        if sbxFailed {
            return "The sandbox escape did not complete. Check the logs, then try again."
        }
        if let error = mgr.rcLastError, !error.isEmpty { return error }
        return "RemoteCall did not initialize. Check the logs, then try again."
    }

    private var remoteCallInfoText: String {
        var lines: [String] = []
        if let error = mgr.rcLastError ?? mgr.sbProc?.lastError, !error.isEmpty {
            lines.append("Error: \(error)")
        }
        lines.append("RemoteCall is relatively unstable and may not work properly.")
        if RemoteCall.isLiveContainerRuntime() && !RemoteCall.isLiveProcessRuntime() {
            lines.append("RemoteCall needs a PAC-enabled LiveContainer launch context. The main exploit may still work when RemoteCall is unavailable.")
        }
        if isdebugged() {
            lines.append("Not available while a debugger is attached.")
        }
        if isIOS16() {
            lines.append("iOS 16 tip: Open Control Center after tapping Initialize RemoteCall. This significantly improves the success rate and speed.")
            lines.append("If initialization fails after about 2 minutes, close and reopen Astral.")
        }
        return lines.joined(separator: "\n\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack {
                    Label("Exploit status", systemImage: anyFailure ? "exclamationmark.triangle.fill" : "bolt.shield.fill")
                        .foregroundStyle(anyFailure ? Color.red : Color.primary)
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.bold())
                        .accessibilityHidden(true)
                }
                .font(.subheadline.weight(.semibold))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(expanded ? "Expanded" : "Collapsed"))

            if expanded {
                statusRow(
                    color: exploitColor,
                    title: "Exploit",
                    detail: exploitDetail,
                    detailColor: exploitFailed ? .red : .secondary,
                    action: { AnyView(exploitAction) }
                )

                if exploitRunning {
                    progressRow(percent: exploitPercent, indeterminate: exploitIndeterminate)
                }

                Divider()

                statusRow(
                    color: rcColor,
                    title: "RemoteCall",
                    detail: rcDetail,
                    detailColor: rcFailed ? .red : .secondary,
                    action: {
                        AnyView(
                            HStack(spacing: 6) {
                                Button {
                                    showInfo = true
                                } label: {
                                    Image(systemName: "info.circle")
                                        .font(.body)
                                        .foregroundStyle(.secondary)
                                        .frame(width: 32, height: 32)
                                        .background(Color.secondary.opacity(0.14), in: Circle())
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("RemoteCall information")
                                rcAction
                            }
                        )
                    }
                )

                if rcRunning {
                    progressRow(percent: nil, indeterminate: true)
                }

                if anyFailure && !failureDismissed {
                    Divider()
                    failurePane
                }
            }
        }
        .padding(.vertical, 4)
        .onChange(of: anyFailure) { isFailed in
            if isFailed { failureDismissed = false }
        }
        .onChange(of: exploitRunning || rcRunning) { running in
            if running { failureDismissed = false }
        }
        .sheet(isPresented: $showInfo) {
            NavigationStack {
                ScrollView {
                    Text(remoteCallInfoText)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .astralSurface()
                .navigationTitle("RemoteCall")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showInfo = false }
                    }
                }
            }
            .presentationDetents([.medium])
        }
    }

    private func statusRow(color: Color, title: String, detail: String,
                           detailColor: Color, action: () -> AnyView) -> some View {
        let name = Text(title).font(.subheadline.weight(.semibold))
        let badge = HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6).accessibilityHidden(true)
            Text(detail).font(.caption.weight(.semibold)).foregroundStyle(detailColor)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(color.opacity(0.14), in: Capsule())
        let controls = action()
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                name
                badge
                Spacer(minLength: 4)
                controls
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 8) {
                name
                badge
                controls
            }
        }
    }

    @ViewBuilder private var exploitAction: some View {
        if exploitReady {
            Label("Ready", systemImage: "checkmark.circle.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.green)
                .labelStyle(.titleAndIcon)
        } else if mgr.dsready && !mgr.hasOffsets {
            Button {
                onFetchKernelcache()
            } label: {
                HStack(spacing: 5) {
                    if dlingkcache {
                        ProgressView().controlSize(.mini)
                    }
                    Text(dlingkcache ? "Fetching" : "Kernelcache")
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .tint(accentColor)
            .disabled(dlingkcache)
        } else if exploitRunning {
            Button {} label: {
                HStack(spacing: 5) {
                    ProgressView().controlSize(.mini)
                    Text("Running")
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .tint(accentColor)
            .disabled(true)
        } else {
            Button("Initialize") {
                onInitialize()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .tint(accentColor)
            .disabled(initializeDisabled)
        }
    }

    @ViewBuilder private var rcAction: some View {
        if mgr.rcready {
            Button("Remove") {
                mgr.rcdestroy()
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .tint(.red)
        } else if rcRunning {
            Button {} label: {
                HStack(spacing: 5) {
                    ProgressView().controlSize(.mini)
                    Text("Connecting")
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .tint(accentColor)
            .disabled(true)
        } else {
            Button("Initialize") {
                initializeRemoteCall()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .tint(accentColor)
            .disabled(!mgr.dsready || isdebugged() || mgr.rcrunning || mgr.rcready)
        }
    }

    private func progressRow(percent: Int?, indeterminate: Bool) -> some View {
        HStack(spacing: 8) {
            if indeterminate {
                ProgressView()
                    .progressViewStyle(.linear)
                    .tint(accentColor)
                Text("…")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
            } else {
                let value = min(100, max(0, percent ?? 0))
                ProgressView(value: Double(value), total: 100)
                    .tint(accentColor)
                Text("\(value)%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 36, alignment: .trailing)
            }
        }
    }

    private func initializeRemoteCall() {
        mgr.rcinit(process: "SpringBoard", migbypass: false) { success in
            if success {
                mgr.logmsg("rc init succeeded!")
                let pid = mgr.rccall(name: "getpid")
                mgr.logmsg("remote getpid() returned: \(pid)")
            } else {
                mgr.logmsg("rc init failed")
                mgr.rcfailed = true
            }
        }
    }

    private var failurePane: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Label(failureHeadline, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.red)
                Spacer(minLength: 0)
                Button {
                    failureDismissed = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.secondary.opacity(0.12), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss failure")
            }

            Text(failureMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                copyLogs()
            } label: {
                Label(copiedLogs ? "Copied" : "Copy Logs",
                      systemImage: copiedLogs ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .tint(.red)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func copyLogs() {
        let text = globallogger.logs.isEmpty
            ? mgr.log
            : globallogger.logs.joined(separator: "\n")
        UIPasteboard.general.string = text
        Haptic.shared.feedback(.copyLogs)
        copiedLogs = true
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            copiedLogs = false
        }
    }
}

private struct AstralDashboardNotice: Identifiable {
    let id = UUID()
    let text: String
}

private struct AstralDashboardBanner: View {
    @AppStorage("astral.accent") private var accent = "Violet"
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "bolt.circle.fill")
                .foregroundStyle(AstralPalette.color(accent))
                .accessibilityHidden(true)
            Text(text).font(.subheadline.weight(.medium))
            Spacer(minLength: 0)
            Button(action: dismiss) {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Dismiss notification")
        }
        .padding(.leading, 14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).stroke(AstralPalette.color(accent).opacity(0.45))
                .allowsHitTesting(false)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 4)
    }
}

private struct AstralDashboardHeader: View {
    let title: String
    @Binding var expanded: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { expanded.toggle() }
        } label: {
            HStack {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "chevron.down")
                    .rotationEffect(.degrees(expanded ? 0 : -90))
                    .accessibilityHidden(true)
            }
            .textCase(nil)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(Text(expanded ? "Expanded" : "Collapsed"))
    }
}

private struct AstralCardBackground: View {
    @AppStorage("astral.accent") private var accent = "Violet"

    var body: some View {
        let color = AstralPalette.color(accent)
        LinearGradient(colors: [color.opacity(0.50), color.opacity(0.14), .clear],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .background(Color(uiColor: .systemBackground))
    }
}
