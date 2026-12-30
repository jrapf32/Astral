//
//  ContentView.swift
//  lara
//
//  Created by ruter on 23.03.26.
//

import SwiftUI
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
    @State private var showDSCheckmark: Bool = false
    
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
                        AstralProgressDemo()
                    }
                } header: {
                    AstralDashboardHeader(title: "Shortcuts", expanded: $shortcutsExpanded)
                }
                AlertsSection
                KRWSection
                RCSection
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
    
    private var AlertsSection: some View {
        Section {
            if !mgr.hasOffsets {
                PlainAlert(title: "No offsets found!", icon: "exclamationmark.triangle.fill", text: "Kernelcache offsets are missing. Click \"Run Exploit\" and then fetch the offsets.")
            }
        }
    }
    
    private var KRWSection: some View {
        Section {
            LabeledContent(content: {
                if mgr.dsready {
                    if showDSCheckmark {
                        Image(systemName: "checkmark.circle")
                    } else {
                        HStack {
                            Text("100%")
                                .monospacedDigit()
                            ProgressView()
                        }
                    }
                } else if mgr.dsrunning {
                    HStack {
                        Text("\(Int((min(max(mgr.dsprogress, 0), 1) * 100).rounded()))%")
                            .monospacedDigit()
                        ProgressView()
                    }
                } else if mgr.dsattempted && mgr.dsfailed {
                    Image(systemName: "xmark.circle")
                }
            }) {
                Button("Run Exploit", action: {
                    offsets_init()
                    mgr.run()
                })
                .disabled(mgr.dsready || mgr.dsrunning || isdebugged())
            }
            .onChange(of: mgr.dsready) { ready in
                guard ready else {
                    showDSCheckmark = false
                    return
                }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    showDSCheckmark = true
                }
            }
            
            if !mgr.hasOffsets {
                Button {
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
                } label: {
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
            } else {
                if selectedmethod == .hybrid {
                    LabeledContent(content: {
                        if mgr.vfsready && mgr.sbxready {
                            Image(systemName: "checkmark.circle")
                        } else if mgr.vfsrunning || mgr.sbxrunning {
                            HStack {
                                Text("Running...")
                                ProgressView()
                            }
                        } else if (mgr.vfsattempted && mgr.vfsfailed) || (mgr.sbxattempted && mgr.sbxfailed) {
                            Image(systemName: "xmark.circle")
                        }
                    }) {
                        Button("Initialize System", action: {
                            mgr.vfsinit()
                            mgr.sbxescape()
                        })
                        .disabled(!mgr.hasOffsets || !mgr.dsready || mgr.vfsrunning || mgr.sbxrunning || (mgr.vfsready && mgr.sbxready))
                    }
                }
                
                // initalize vfs
                if selectedmethod == .vfs {
                    LabeledContent(content: {
                        if mgr.vfsready {
                            Image(systemName: "checkmark.circle")
                        } else if mgr.vfsrunning {
                            HStack {
                                Text("\(Int(mgr.dsprogress * 100))%")
                                ProgressView()
                            }
                        } else if mgr.vfsattempted && mgr.vfsfailed {
                            Image(systemName: "xmark.circle")
                        }
                    }) {
                        Button("Initialize VFS", action: {
                            mgr.vfsinit()
                        })
                        .disabled(!mgr.dsready || mgr.vfsready || mgr.vfsrunning || isdebugged())
                    }
                }
                
                // escape sandbox
                if selectedmethod == .sbx {
                    LabeledContent(content: {
                        if mgr.sbxready {
                            Image(systemName: "checkmark.circle")
                        } else if mgr.sbxrunning {
                            HStack {
                                Text("Running...")
                                ProgressView()
                            }
                        } else if mgr.sbxattempted && mgr.sbxfailed {
                            Image(systemName: "xmark.circle")
                        }
                    }) {
                        Button("Escape Sandbox", action: {
                            mgr.sbxescape()
                        })
                        .disabled(!mgr.dsready || mgr.sbxready || mgr.sbxrunning || isdebugged())
                    }
                }
            }
        } header: {
            HeaderLabel(text: "Kernel Read Write", icon: "externaldrive")
        } footer: {
            if isdebugged() {
                Text("Not available while a debugger is attached.")
            }
        }
    }
    
    private var RCSection: some View {
        Group {
            #if !DISABLE_REMOTECALL
            Section {
                // init remotecall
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
                    Button("Initalize RemoteCall", action: {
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
                
                // destroy remotecall
                if mgr.rcready {
                    Button("Destroy Remotecall", action: {
                        mgr.rcdestroy()
                    })
                }
            } header: {
                HeaderLabel(text: "RemoteCall", icon: "syringe")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    if let error = mgr.rcLastError ?? mgr.sbProc?.lastError {
                        Text("Error: \(error)")
                            .foregroundColor(.red)
                    }
                    if RemoteCall.isLiveContainerRuntime() && !RemoteCall.isLiveProcessRuntime() {
                        Text("RemoteCall needs a PAC-enabled LiveContainer launch context. The main exploit may still work when RemoteCall is unavailable.")
                    }
                    if isdebugged() {
                        Text("Not available when a debugger is attached.")
                    }
                    Text("RemoteCall is relatively unstable and may not work properly.")
                    if isIOS16() {
                        Text("iOS 16 tip: Open Control Center after tapping Initialize RemoteCall. This significantly improves the success rate and speed.")
                            .fontWeight(.semibold)
                            .foregroundColor(.orange)
                        Text("If initialization fails after about 2 minutes, respring, relaunch Astral, and try again.")
                            .fontWeight(.semibold)
                            .foregroundColor(.red)
                    }
                }
                .font(.footnote)
            }
            #endif
        }
    }
    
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

// Visual sample only. The animation belongs to this row and stops when it closes.
private struct AstralProgressDemo: View {
    @State private var expanded = false
    @State private var percent = 0
    @State private var failed = false
    @State private var replayID = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                expanded.toggle()
                restart()
            } label: {
                HStack {
                    Label("Progress demo", systemImage: "play.circle")
                    Spacer()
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
                AstralProgress(percent: percent, failed: failed)
                HStack {
                    Button("Replay") { restart() }
                    Button("Preview failure") {
                        failed = true
                        if percent == 100 { percent = 60 }
                    }
                    .disabled(failed)
                }
                .font(.subheadline)
                .buttonStyle(.bordered)
                Text("Simulated progress only")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 6)
            }
        }
        .task(id: replayID) {
            guard expanded, !failed, percent < 100 else { return }
            let id = replayID
            while percent < 100 {
                do { try await Task.sleep(nanoseconds: 65_000_000) }
                catch { return }
                guard !Task.isCancelled, expanded, !failed, id == replayID else { return }
                percent += 1
            }
        }
    }

    private func restart() {
        percent = 0
        failed = false
        replayID = UUID()
    }
}

private struct AstralProgress: View {
    let percent: Int
    var failed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shake = false

    private var value: Int { min(100, max(0, percent)) }
    private var complete: Bool { !failed && value == 100 }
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
            .frame(height: 4)

            Text("\(value)%")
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
        .accessibilityLabel(Text(failed ? "Demo failed" : complete ? "Demo complete" : "Demo progress"))
        .accessibilityValue(Text("\(value) percent"))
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
