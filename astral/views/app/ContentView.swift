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
                        NavigationLink("Storage details") { LaraStorageView() }
                    }
                } header: {
                    AstralDashboardHeader(title: "Astral app data", expanded: $storageExpanded)
                }
                Section {
                    if shortcutsExpanded {
                        NavigationLink {
                            AppearanceWorkbench()
                        } label: {
                            AstralRow("Astral Studio", "wand.and.stars", detail: "Preview a Home Screen layout")
                        }
                        NavigationLink {
                            AstralLibrary()
                        } label: {
                            AstralRow("Saved Layouts", "square.stack.fill", detail: "Browse your presets")
                        }
                    }
                } header: {
                    AstralDashboardHeader(title: "Shortcuts", expanded: $shortcutsExpanded)
                }
                ExploitSection
                ActionsSection
                DebugSection
                if selectedlogsdisplaymode == .content {
                    InlineLogSection(logger: globallogger)
                }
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
    
    private var methodInitialized: Bool {
        switch selectedmethod {
        case .hybrid: return mgr.vfsready && mgr.sbxready
        case .vfs: return mgr.vfsready
        case .sbx: return mgr.sbxready
        }
    }
    
    private var allInitialized: Bool {
        mgr.dsready && methodInitialized
    }
    
    private var initializeDisabled: Bool {
        initializing || mgr.dsrunning || mgr.vfsrunning || mgr.sbxrunning ||
        isdebugged() || allInitialized || (mgr.dsready && !mgr.hasOffsets)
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
            if !mgr.hasOffsets {
                PlainAlert(title: "No offsets found!", icon: "exclamationmark.triangle.fill", text: "Kernelcache offsets are missing. Tap Initialize, then fetch the kernelcache once the kernel is ready.")
            }
            ExploitStatusCard()
            initializeRow
            if !mgr.hasOffsets {
                fetchKernelcacheRow
            }
            #if !DISABLE_REMOTECALL
            remoteCallRows
            #endif
        } header: {
            HeaderLabel(text: "Exploit & RemoteCall", icon: "bolt.shield.fill")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                #if !DISABLE_REMOTECALL
                if let error = mgr.rcLastError ?? mgr.sbProc?.lastError {
                    Text("Error: \(error)")
                        .foregroundColor(.red)
                }
                if RemoteCall.isLiveContainerRuntime() && !RemoteCall.isLiveProcessRuntime() {
                    Text("RemoteCall needs a PAC-enabled LiveContainer launch context. The main exploit may still work when RemoteCall is unavailable.")
                }
                #endif
                if isdebugged() {
                    Text("Not available while a debugger is attached.")
                }
                #if !DISABLE_REMOTECALL
                Text("RemoteCall is relatively unstable and may not work properly.")
                if isIOS16() {
                    Text("iOS 16 tip: Open Control Center after tapping Initialize RemoteCall. This significantly improves the success rate and speed.")
                        .fontWeight(.semibold)
                        .foregroundColor(.orange)
                    Text("If initialization fails after about 2 minutes, respring, relaunch Astral, and try again.")
                        .fontWeight(.semibold)
                        .foregroundColor(.red)
                }
                #endif
            }
            .font(.footnote)
        }
    }
    
    private var initializeRow: some View {
        LabeledContent(content: {
            if initializing || mgr.dsrunning || mgr.vfsrunning || mgr.sbxrunning {
                HStack {
                    Text("Running...")
                    ProgressView()
                }
            } else if allInitialized {
                Image(systemName: "checkmark.circle")
            } else if mgr.dsattempted && mgr.dsfailed {
                Image(systemName: "xmark.circle")
            } else if mgr.dsready && (mgr.vfsattempted && mgr.vfsfailed || mgr.sbxattempted && mgr.sbxfailed) {
                Image(systemName: "xmark.circle")
            }
        }) {
            Button("Initialize", action: initialize)
                .disabled(initializeDisabled)
        }
    }
    
    private var fetchKernelcacheRow: some View {
        Button(action: fetchKernelcache) {
            if dlingkcache {
                HStack {
                    Text("Fetching Kernelcache...")
                    Spacer()
                    ProgressView()
                }
            } else {
                Text("Fetch Kernelcache")
            }
        }
        .disabled(dlingkcache || !mgr.dsready)
    }
    
    #if !DISABLE_REMOTECALL
    @ViewBuilder
    private var remoteCallRows: some View {
        LabeledContent(content: {
            if mgr.rcready {
                Image(systemName: "checkmark.circle")
            } else if mgr.rcrunning {
                HStack {
                    Text("Running...")
                    ProgressView()
                }
            } else if mgr.rcfailed {
                Image(systemName: "xmark.circle")
            }
        }) {
            Button("Initialize RemoteCall", action: {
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
            })
            .disabled(!mgr.dsready || isdebugged() || mgr.rcrunning || mgr.rcready)
        }

        if mgr.rcready {
            Button("Destroy RemoteCall", role: .destructive, action: {
                mgr.rcdestroy()
            })
        }
    }
    #endif
    
    private var ActionsSection: some View {
        Section(header: HeaderLabel(text: "Actions", icon: "wrench.and.screwdriver")) {
            Button("Respring", action: {
                mgr.respring()
            })
            
            Button("Panic!", action: {
                mgr.panic()
            })
            
            if isdebugged() {
                Button("Detach Debugger", action: {
                    exit(0)
                })
            }
        }
    }
    
    private var DebugSection: some View {
        Group {
            if weonadebugbuild_pjbweouttahereexclamationmark {
                if mgr.dsready {
                    Section(header: HeaderLabel(text: "Debug Only", icon: "ant")) {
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

private struct ExploitStage {
    let title: String
    let detail: String
    let percent: Int
    let indeterminate: Bool
    let failed: Bool
    let statusText: String
    let accessibilityLabel: String
}

private struct ExploitStatusCard: View {
    @EnvironmentObject private var mgr: laramgr
    @State private var expanded = true
    @State private var failureDismissed = false
    @State private var copiedLogs = false

    private var stage: ExploitStage {
        if mgr.dsrunning {
            let value = Int((min(max(mgr.dsprogress, 0), 1) * 100).rounded())
            return ExploitStage(
                title: "Kernel exploit",
                detail: "Running the kernel exploit…",
                percent: value, indeterminate: false, failed: false,
                statusText: "\(value)%", accessibilityLabel: "Kernel exploit progress"
            )
        }
        if mgr.vfsrunning {
            let value = Int((min(max(mgr.vfsprogress, 0), 1) * 100).rounded())
            return ExploitStage(
                title: "Initializing VFS",
                detail: "Preparing file system access through the exploit…",
                percent: value, indeterminate: false, failed: false,
                statusText: "\(value)%", accessibilityLabel: "VFS initialization progress"
            )
        }
        if mgr.sbxrunning {
            return ExploitStage(
                title: "Sandbox escape",
                detail: "Applying the SpringBoard sandbox token…",
                percent: 0, indeterminate: true, failed: false,
                statusText: "Working", accessibilityLabel: "Sandbox escape progress"
            )
        }
        if mgr.rcrunning {
            return ExploitStage(
                title: "Initializing RemoteCall",
                detail: "Connecting to SpringBoard…",
                percent: 0, indeterminate: true, failed: false,
                statusText: "Working", accessibilityLabel: "RemoteCall initialization progress"
            )
        }
        if mgr.dsattempted && mgr.dsfailed && !mgr.dsready {
            let value = Int((min(max(mgr.dsprogress, 0), 1) * 100).rounded())
            return ExploitStage(
                title: "Kernel exploit failed",
                detail: "Check the log, then try Initialize again.",
                percent: value, indeterminate: false, failed: true,
                statusText: "Failed", accessibilityLabel: "Kernel exploit progress"
            )
        }
        if mgr.vfsattempted && mgr.vfsfailed && !mgr.vfsready && mgr.dsready {
            return ExploitStage(
                title: "VFS initialization failed",
                detail: "Check the log, then try Initialize again.",
                percent: 100, indeterminate: false, failed: true,
                statusText: "Failed", accessibilityLabel: "VFS initialization progress"
            )
        }
        if mgr.sbxattempted && mgr.sbxfailed && !mgr.sbxready && mgr.dsready {
            return ExploitStage(
                title: "Sandbox escape failed",
                detail: "Check the log, then try Initialize again.",
                percent: 100, indeterminate: false, failed: true,
                statusText: "Failed", accessibilityLabel: "Sandbox escape progress"
            )
        }
        if mgr.rcfailed && !mgr.rcready && mgr.dsready {
            return ExploitStage(
                title: "RemoteCall failed",
                detail: mgr.rcLastError ?? "Check the log, then try Initialize RemoteCall again.",
                percent: 100, indeterminate: false, failed: true,
                statusText: "Failed", accessibilityLabel: "RemoteCall initialization progress"
            )
        }
        if mgr.dsready {
            let detail: String
            if !mgr.hasOffsets {
                detail = "Fetch the kernelcache below to finish preparing the session."
            } else if mgr.vfsready || mgr.sbxready {
                detail = "Kernel and system access are ready. Open Astral Studio to apply tweaks."
            } else {
                detail = "Kernel access is ready. Tap Initialize below to finish setup."
            }
            return ExploitStage(
                title: "Exploit ready",
                detail: detail,
                percent: 100, indeterminate: false, failed: false,
                statusText: "Ready", accessibilityLabel: "Exploit progress"
            )
        }
        return ExploitStage(
            title: "Not started",
            detail: "Use Initialize below to connect Astral to the kernel session.",
            percent: 0, indeterminate: false, failed: false,
            statusText: "Idle", accessibilityLabel: "Exploit progress"
        )
    }

    private var failureHeadline: String {
        if mgr.dsattempted && mgr.dsfailed && !mgr.dsrunning { return "Kernel exploit failed" }
        if mgr.vfsattempted && mgr.vfsfailed && !mgr.vfsrunning { return "VFS initialization failed" }
        if mgr.sbxattempted && mgr.sbxfailed && !mgr.sbxrunning { return "Sandbox escape failed" }
        return "RemoteCall failed"
    }

    private var failureMessage: String {
        if mgr.dsattempted && mgr.dsfailed && !mgr.dsrunning {
            return "The kernel exploit did not complete. Check the logs, then try again."
        }
        if mgr.vfsattempted && mgr.vfsfailed && !mgr.vfsrunning {
            return "The VFS was not initialized. Check the logs, then try again."
        }
        if mgr.sbxattempted && mgr.sbxfailed && !mgr.sbxrunning {
            return "The sandbox escape did not complete. Check the logs, then try again."
        }
        if let error = mgr.rcLastError, !error.isEmpty { return error }
        return "RemoteCall did not initialize. Check the logs, then try again."
    }

    var body: some View {
        let snapshot = stage
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
            } label: {
                HStack {
                    Label("Exploit status",
                          systemImage: snapshot.failed ? "exclamationmark.triangle.fill" : "bolt.shield.fill")
                        .foregroundStyle(snapshot.failed ? Color.red : Color.primary)
                    Spacer()
                    Text(snapshot.statusText)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(snapshot.failed ? Color.red : Color.secondary)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.caption.bold())
                        .accessibilityHidden(true)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(Text(expanded ? "Expanded" : "Collapsed"))

            if expanded {
                AstralProgress(percent: snapshot.percent, failed: snapshot.failed,
                               indeterminate: snapshot.indeterminate,
                               accessibilityTitle: snapshot.accessibilityLabel)
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.title).font(.subheadline.weight(.semibold))
                    Text(snapshot.detail).font(.footnote).foregroundStyle(.secondary)
                }
                .padding(.bottom, 4)

                if snapshot.failed && !failureDismissed {
                    failurePane
                }
            }
        }
        .onChange(of: snapshot.failed) { isFailed in
            if isFailed { expanded = true }
        }
    }

    private var failurePane: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Label(failureHeadline, systemImage: "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.red)
                Spacer(minLength: 0)
                Button {
                    failureDismissed = true
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.secondary.opacity(0.14), in: Circle())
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
            .font(.footnote.weight(.medium))
            .buttonStyle(.bordered)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.red.opacity(0.28))
                .allowsHitTesting(false)
        }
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

private struct AstralProgress: View {
    let percent: Int
    var failed = false
    var indeterminate = false
    var accessibilityTitle = "Progress"
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shake = false

    private var value: Int { min(100, max(0, percent)) }
    private var complete: Bool { !failed && !indeterminate && value == 100 }
    @AppStorage("astral.accent") private var accent = "Violet"
    private var highlight: Color { AstralPalette.color(accent) }
    private var color: Color { failed ? .red : complete ? .green : highlight }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if failed {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                } else if complete {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if reduceMotion {
                    Image(systemName: "hourglass").foregroundStyle(highlight)
                } else {
                    ProgressView().progressViewStyle(.circular).tint(highlight)
                }
            }
            .font(.title3)
            .frame(width: 24, height: 24)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: complete)

            Group {
                if indeterminate {
                    ProgressView().progressViewStyle(.linear).tint(highlight)
                } else {
                    GeometryReader { proxy in
                        let width = proxy.size.width * CGFloat(value) / 100
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.15))
                            Capsule().fill(color).frame(width: max(0, width))
                            if !failed && !complete && value > 0 {
                                Circle().fill(highlight)
                                    .shadow(color: highlight, radius: 4)
                                    .offset(x: max(0, width - 4))
                            }
                        }
                        .animation(reduceMotion ? nil : .linear(duration: 0.08), value: value)
                    }
                }
            }
            .frame(height: 4)

            Text(indeterminate ? "…" : "\(value)%")
                .font(.subheadline.monospacedDigit().weight(.medium))
                .foregroundStyle(failed || complete ? color : Color.white)
                .fixedSize()
                .frame(minWidth: 48, alignment: .trailing)
        }
        .padding(16)
        .background(Color(white: 0.115), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .offset(x: shake ? 3 : 0)
        .onChange(of: failed) { error in
            guard error && !reduceMotion else { return }
            withAnimation(.linear(duration: 0.055).repeatCount(5, autoreverses: true)) { shake = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { shake = false }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(failed ? "\(accessibilityTitle) failed" : complete ? "\(accessibilityTitle) complete" : accessibilityTitle))
        .accessibilityValue(Text(indeterminate ? "Working" : "\(value) percent"))
    }
}

private struct AstralCardBackground: View {
    @AppStorage("astral.accent") private var accent = "Violet"

    var body: some View {
        let color = AstralPalette.color(accent)
        LinearGradient(colors: [color.opacity(0.50), color.opacity(0.14), .clear],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .background(Color.black)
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
