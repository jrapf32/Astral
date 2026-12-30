//
//  SettingsView.swift
//  lara
//
//  Created by ruter on 29.03.26.
//

import SwiftUI
import Combine
import UIKit
import UniformTypeIdentifiers

enum method: String, CaseIterable {
    case vfs = "VFS"
    case sbx = "SBX"
    case hybrid = "Hybrid"
}

enum kernelbackend: Int, CaseIterable {
    case auto = 0
    case darksword = 1
    case terminus = 2

    var title: String {
        switch self {
        case .auto: return "Auto"
        case .darksword: return "DarkSword"
        case .terminus: return "Terminus"
        }
    }
}

enum fmAppsDisplayMode: String, CaseIterable {
    case UUID = "UUID"
    case bundleID = "Bundle ID"
    case appName = "App Name"
}

enum logsdisplaymode: String, CaseIterable {
    case tabs = "In Tabs"
    case toolbar = "In Toolbar"
    case content = "Directly in ContentView"
}

struct SettingsView: View {
    @State private var replayWelcome = false
    @AppStorage("astral.theme") private var theme = "System"
    @AppStorage("astral.accent") private var accent = "Violet"
    @State private var appIcon = AstralIcon.current
    @EnvironmentObject var mgr: laramgr
    
    @AppStorage("selectedMethod") private var selectedMethod: method = .hybrid
    @AppStorage("keepAlive") private var keepAlive: Bool = false
    @AppStorage("autoReapplyAfterRespring") private var autoReapplyAfterRespring: Bool = true
    @AppStorage("stashKRW") private var stashKRW: Bool = false
    @AppStorage("keepSpringBoardRemoteCallAliveIOS16") private var keepSpringBoardRemoteCallAliveIOS16: Bool = false
    @AppStorage("kernelBackend") private var selectedKernelBackend: kernelbackend = .auto
    
    @State private var dlingkcache: Bool = false
    @State private var showkcacheimport: Bool = false
    @State private var importingkcache: Bool = false
    @State private var showkcachetips: Bool = false
    @State private var stashingKRWNow: Bool = false
    
    @AppStorage("logsdisplaymode") private var selectedlogdisplaymode: logsdisplaymode = .toolbar
    @AppStorage("loggerNoBS") private var loggerNoBS: Bool = true
    
    @AppStorage("showFMInTabs") private var showFMInTabs: Bool = true
    @AppStorage("selectedFMAppsDisplayMode") private var selectedFMAppsDisplayMode: fmAppsDisplayMode = .appName
    @AppStorage("fmRecursiveSearch") private var fmRecursiveSearch: Bool = false
    
    @AppStorage("rcDockUnlimited") private var rcDockUnlimited: Bool = false
    
    var body: some View {
        NavigationStack {
            List {
                Section(header: HeaderLabel(text: "About", icon: "info.circle")) {
                    AppInfoCell(icon: Image(appIcon.preview))
                    AstralReleaseStatus()
                    Button { replayWelcome = true } label: {
                        AstralRow("Replay Welcome", "sparkles", detail: "Personalize Astral again")
                    }
                    .buttonStyle(.plain)
                    NavigationLink {
                        AstralIconPicker(selected: $appIcon)
                    } label: {
                        LabeledContent { Text(appIcon.title) } label: { AstralRow("App Icon", "app.fill") }
                    }
                    .onAppear { appIcon = AstralIcon.current }
                    NavigationLink { LaraStorageView() } label: { AstralRow("Astral Storage", "internaldrive.fill") }
                    NavigationLink {
                        DeviceInformationView()
                    } label: {
                        AstralRow("Device Information", "info.circle.fill")
                    }
                    NavigationLink { CreditsView() } label: { AstralRow("Credits", "person.2.fill") }
                }
                
                Section {
                    Picker("Appearance", selection: $theme.astralFeedback()) {
                        ForEach(["System", "Light", "Dark", "OLED Black"], id: \.self) { option in
                            Text(option).tag(option)
                        }
                    }
                    .tint(AstralPalette.color(accent))
                    .id(accent)
                    AstralSwatches(selection: $accent.astralFeedback())
                } header: {
                    Label("Personalization", systemImage: "paintpalette.fill")
                }

                Section {
                    Picker("", selection: $selectedMethod) {
                        ForEach(method.allCases, id: \.self) { method in
                            Text(method.rawValue).tag(method)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Kernel Backend", selection: $selectedKernelBackend) {
                        ForEach(kernelbackend.allCases, id: \.self) { backend in
                            Text(backend.title).tag(backend)
                        }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: selectedKernelBackend) { backend in
                        ds_set_kernel_backend(Int32(backend.rawValue))
                    }
                    
                    NavigationLink("Modify Offsets", destination: OffsetManagementView())
                } header: {
                    HeaderLabel(text: "Exploit", icon: "ant")
                } footer: {
                    Text("Auto uses DarkSword on iOS 16 - 26.0.x and Terminus on iOS 27.0 - 27.2.1. Terminus requires the exact kernelcache for this device/build and a compatible ANE layout. Changing the backend requires restarting the app before running the exploit.")
                }
                
                // kernelcache
                Section {
                    if !mgr.hasOffsets {
                        // this does not need to be here any longer, but i'll keep it here anyways.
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
                               
                        LabeledContent(content: {
                            Button(action: {
                                showkcachetips.toggle()
                            }) {
                                Image(systemName: "info.circle")
                            }
                        }) {
                            Button("Import Kernelcache", action: {
                                guard !importingkcache else { return }
                                showkcacheimport = true
                            })
                            .disabled(dlingkcache || importingkcache)
                        }
                    } else {
                        Button("Remove Kernelcache", action: {
                            Alertinator.shared.alert(title: "Clear Kernelcache Data?", body: "This will delete all kernelcache data and remove saved offsets. You will have to refetch the data to use Astral again.", actionLabel: "Confirm", action: {
                                clearKcacheData()
                            })
                        })
                        .foregroundColor(.red)
                    }
                } header: {
                    HeaderLabel(text: "Kernelcache", icon: "cpu")
                } footer: {
                    if (!mgr.hasOffsets && (!mgr.dsready || (!mgr.vfsready && !mgr.sbxready))) {
                        Text("NOTE: You will have to click \"Run Exploit\" before you can fetch kernelcache.\n\nDeleting and refetching kernelcache may fix some issues. Try doing this before opening a GitHub issue.")
                    } else {
                        Text("Deleting and refetching kernelcache may fix some issues. Try doing this before opening a GitHub issue.")
                    }
                }
                
                // tips
                if showkcachetips {
                    Section {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("How to obtain a kernelcache (macOS)")
                                .font(.footnote.weight(.semibold))
                                .foregroundColor(.primary)
                            
                            Text("1. Download the IPSW tool for your device.")
                            if let link = URL(string: "https://github.com/blacktop/ipsw/releases") {
                                Link(link.absoluteString, destination: link)
                            }
                            
                            Text("2. Extract the archive.")
                            Text("3. Open Terminal.")
                            Text("4. Navigate to the extracted folder:")
                            Text("cd /path/to/ipsw_3.1.671_something_something/")
                                .font(.system(.caption2, design: .monospaced))
                                .textSelection(.enabled)
                                .foregroundColor(.primary)
                            
                            Text("5. Extract the kernel:")
                            Text("./ipsw extract --kernel [drag your ipsw here]")
                                .font(.system(.caption2, design: .monospaced))
                                .textSelection(.enabled)
                                .foregroundColor(.primary)
                            
                            Text("6. Get the kernelcache file.")
                            Text("7. Transfer the kernelcache to your iCloud or iPhone.")
                            Text("8. Tap the button above and select the kernelcache, for example kernelcache.release.iPhone14,3.")
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .padding(.vertical, 4)
                    }
                }
                
                Section(header: HeaderLabel(text: "App", icon: "gearshape"), footer: Text("If keep alive is enabled, the app will continue running even if it is minimized. Auto-Reapply keeps Astral alive with silent audio in the background, watches for SpringBoard to respawn after a respring, and reinitializes RemoteCall automatically. It disables itself if two resprings happen within 30 seconds.")) {
                    Toggle("Keep Alive", isOn: $keepAlive)
                        .onChange(of: keepAlive) { _ in
                            if keepAlive {
                                if !kaenabled { toggleka() }
                            } else {
                                if kaenabled { toggleka() }
                            }
                        }
                    Toggle("Auto-Reapply After Respring", isOn: $autoReapplyAfterRespring)
                        .onChange(of: autoReapplyAfterRespring) { _ in
                            mgr.autoReapplySettingChanged()
                        }
                    NavigationLink {
                        HapticSettingsView()
                    } label: {
                        AstralRow("Haptics", "waveform")
                    }
                    NavigationLink { DiagnosticsSummary() } label: { AstralRow("Local Diagnostics", "chart.bar.fill") }
                    Toggle("Disable Log Dividers", isOn: $loggerNoBS.astralFeedback())
                    Picker("Logs Display", selection: $selectedlogdisplaymode.astralFeedback()) {
                        ForEach(logsdisplaymode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                }
                
                Section(header: HeaderLabel(text: "File Manager", icon: "folder"), footer: Text("Display Mode lets you change the way app folders get displayed in the file manager.")) {
                    Picker("Display Mode", selection: $selectedFMAppsDisplayMode.astralFeedback()) {
                        ForEach(fmAppsDisplayMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    Toggle("Recursive Search in File Manager", isOn: $fmRecursiveSearch.astralFeedback())
                    Toggle("Show File Manager in Tabs", isOn: $showFMInTabs.astralFeedback())
                }
                
                #if !DISABLE_REMOTECALL
                Section(header: HeaderLabel(text: "RemoteCall", icon: "syringe")) {
                    Toggle("Stash KRW primitives", isOn: $stashKRW)
                        .onChange(of: stashKRW) { enabled in
                            if enabled && isIOS16() {
                                Alertinator.shared.alert(
                                    title: "iOS 16 Warning",
                                    body: "Saving KRW on iOS 16 is currently unstable. If it fails, manually stash KRW a few more times."
                                )
                            }
                        }
                    if isIOS16() {
                        Toggle("Keep SpringBoard RemoteCall alive in background", isOn: $keepSpringBoardRemoteCallAliveIOS16)
                        Text("Warning: If Astral exits while RemoteCall is active, SpringBoard may respring.")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(.red)

                        Button {
                            guard !stashingKRWNow else { return }
                            stashingKRWNow = true
                            mgr.stashKRWToLaunchd { success in
                                stashingKRWNow = false
                                if success {
                                    Alertinator.shared.alert(
                                        title: "KRW Stashed",
                                        body: "KRW primitives were successfully stashed to launchd."
                                    )
                                } else {
                                    let error = mgr.rcLastError ?? "Please try manually stashing KRW a few more times."
                                    Alertinator.shared.alert(
                                        title: "Failed to Stash KRW",
                                        body: error
                                    )
                                }
                            }
                        } label: {
                            if stashingKRWNow {
                                HStack {
                                    Text("Stashing KRW to launchd...")
                                    Spacer()
                                    ProgressView()
                                }
                            } else {
                                Text("Stash KRW to launchd now")
                            }
                        }
                        .disabled(!mgr.dsready || mgr.rcrunning || stashingKRWNow || ds_is_terminus_active())
                        if ds_is_terminus_active() {
                            Text("Stashing KRW to launchd is only available with the DarkSword backend.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    Toggle("Allow >10 dock icons", isOn: $rcDockUnlimited)
                }
                #endif
            }
            .astralSurface()
            .navigationTitle("Settings")
            .fullScreenCover(isPresented: $replayWelcome, onDismiss: { appIcon = AstralIcon.current }) {
                AstralWelcome { replayWelcome = false }
            }
            .astralSearch()
            .fileImporter(isPresented: $showkcacheimport, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    importingkcache = true
                    DispatchQueue.global(qos: .userInitiated).async {
                        var ok = false
                        let shouldStopAccess = url.startAccessingSecurityScopedResource()
                        defer {
                            if shouldStopAccess {
                                url.stopAccessingSecurityScopedResource()
                            }
                        }
                        let fm = FileManager.default
                        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
                            let dest = docs.appendingPathComponent("kernelcache")
                            do {
                                if fm.fileExists(atPath: dest.path) {
                                    try fm.removeItem(at: dest)
                                }
                                try fm.copyItem(at: url, to: dest)
                                ok = dlkcache()
                            } catch {
                                print("failed to import kernelcache: \(error)")
                                ok = false
                            }
                        }
                        DispatchQueue.main.async {
                            mgr.hasOffsets = ok
                            importingkcache = false
                        }
                    }
                case .failure:
                    break
                }
            }
        }
    }
    
    private func clearKcacheData() {
        let fm = FileManager.default
        guard let docsPath = fm.urls(for: .documentDirectory, in: .userDomainMask).first else {
            mgr.logmsg("Cannot clear cache: Documents directory unavailable")
            return
        }

        UserDefaults.standard.removeObject(forKey: "lara.kernelcache_path")
        UserDefaults.standard.removeObject(forKey: "lara.kernelcache_size")
        
        let kernelcacheDocPath = docsPath.appendingPathComponent("kernelcache")
        
        do {
            if fm.fileExists(atPath: kernelcacheDocPath.path) {
                try fm.removeItem(at: kernelcacheDocPath)
                mgr.logmsg("Deleted kernelcache from Documents")
            }
        } catch {
            mgr.logmsg("Failed to delete kernelcache: \(error.localizedDescription)")
        }
        
        let tempPath = NSTemporaryDirectory()
        let tempFiles = ["kernelcache.release.ipad", "kernelcache.release.iphone", "kernelcache.release.ipad3", "kernelcache.release.iphone14,3"]
        
        for file in tempFiles {
            let path = tempPath + file
            do {
                if fm.fileExists(atPath: path) {
                    try fm.removeItem(atPath: path)
                    mgr.logmsg("Deleted temp kernelcache: \(file)")
                }
            } catch {
                mgr.logmsg("Failed to delete \(file): \(error.localizedDescription)")
            }
        }
        
        mgr.logmsg("Kernelcache data cleared")
        mgr.hasOffsets = false
    }
}


enum AstralIcon: String, CaseIterable {
    case star = "AppIcon"
    case horizon = "EventHorizon"
    case polaris = "Polaris"
    case orbital = "OrbitalA"

    var title: String {
        switch self {
        case .star: return "Astral Star"
        case .horizon: return "Event Horizon"
        case .polaris: return "Polaris"
        case .orbital: return "Orbital A"
        }
    }

    var preview: String { rawValue + "Preview" }
    var alternateName: String? { self == .star ? nil : rawValue }

    @MainActor static var current: Self {
        Self(rawValue: UIApplication.shared.alternateIconName ?? "") ?? .star
    }
}

private struct AstralIconPicker: View {
    @Binding var selected: AstralIcon
    @Environment(\.scenePhase) private var scenePhase
    @State private var pending: AstralIcon?
    @State private var failure: String?

    var body: some View {
        List {
            Section {
                ForEach(AstralIcon.allCases, id: \.self) { icon in
                    Button {
                        choose(icon)
                    } label: {
                        HStack(spacing: 14) {
                            AstralIconPair(icon: icon)
                            VStack(alignment: .leading) {
                                Text(icon.title).foregroundStyle(.primary)
                                if icon == .star {
                                    Text("Default").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if pending == icon {
                                ProgressView()
                            } else if selected == icon {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.accentColor)
                                    .accessibilityHidden(true)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected == icon ? .isSelected : [])
                    .disabled(pending != nil || !UIApplication.shared.supportsAlternateIcons)
                }
            } footer: {
                if !UIApplication.shared.supportsAlternateIcons {
                    Text("Alternate icons are unavailable in this installation of Astral.")
                } else {
                    Text("Each design includes light and dark artwork. Your Home Screen icon appearance controls which version is shown on supported devices.")
                }
            }
        }
        .astralSurface()
        .navigationTitle("App Icon")
        .onAppear { selected = AstralIcon.current }
        .onChange(of: scenePhase) { phase in
            if phase == .active { selected = AstralIcon.current }
        }
        .alert("Couldn’t Change App Icon", isPresented: Binding(
            get: { failure != nil },
            set: { if !$0 { failure = nil } }
        )) {
            Button("OK", role: .cancel) { failure = nil }
        } message: {
            Text(failure ?? "")
        }
    }

    @MainActor private func choose(_ icon: AstralIcon) {
        guard pending == nil, selected != icon, UIApplication.shared.supportsAlternateIcons else { return }
        pending = icon
        Task { @MainActor in
            defer {
                selected = AstralIcon.current
                pending = nil
            }
            do {
                try await UIApplication.shared.setAlternateIconName(icon.alternateName)
                Haptic.shared.feedback(.settings)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

enum AstralPalette {
    static let names = ["Violet", "Ocean", "Rose", "Mint", "Amber"]

    static func color(_ name: String) -> Color {
        if let rgb = AstralRGB(hex: name) { return rgb.color }
        switch name {
        case "Ocean": return .blue
        case "Rose": return .pink
        case "Mint": return .teal
        case "Amber": return .orange
        default: return Color(red: 0.545, green: 0.361, blue: 0.965)
        }
    }
}

struct AstralSwatches: View {
    @AppStorage("astral.lastCustomAccent") private var custom = "#8B5CF6"
    @State private var editing = false
    @Binding var selection: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("Accent Color", value: selection)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44, maximum: 60), spacing: 6)], alignment: .leading) {
                ForEach(AstralPalette.names + [custom], id: \.self) { name in
                    Button {
                        selection = name
                    } label: {
                        Circle()
                            .fill(AstralPalette.color(name).gradient)
                            .frame(width: 32, height: 32)
                            .overlay { Circle().stroke(Color.primary.opacity(0.25), lineWidth: 1) }
                            .overlay {
                                if selection == name {
                                    Image(systemName: "checkmark")
                                        .font(.footnote.bold()).foregroundStyle(.white)
                                        .shadow(radius: 2)
                                }
                            }
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(name == custom ? "Custom color \(name)" : name))
                    .accessibilityAddTraits(selection == name ? .isSelected : [])
                }
            }
            Button {
                editing = true
            } label: {
                Label("Custom HEX / RGB", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.borderless)
            .sheet(isPresented: $editing) {
                AstralColorEditor(initial: custom) { hex in
                    custom = hex
                    selection = hex
                }
            }
        }
        .padding(.vertical, 5)
    }
}

struct AstralRow: View {
    let title: String
    let symbol: String
    let detail: String?

    init(_ title: String, _ symbol: String, detail: String? = nil) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
    }

    var body: some View {
        HStack(spacing: 12) {
            AstralMenuIcon(symbol: symbol)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.medium)
                if let detail {
                    Text(detail).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, detail == nil ? 1 : 5)
    }
}

private struct AstralSurface: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false
    @Environment(\.colorScheme) private var scheme
    @AppStorage("astral.theme") private var theme = "System"
    @AppStorage("astral.accent") private var accent = "Violet"

    func body(content: Content) -> some View {
        let base = theme == "OLED Black" ? Color.black : Color(uiColor: .systemGroupedBackground)
        let tint = AstralPalette.color(accent)
        return content
            .scrollContentBackground(.hidden)
            .background(base.ignoresSafeArea())
            .accentColor(tint)
            .tint(tint)
            .opacity(reduceMotion || arrived ? 1 : 0.92)
            .onAppear {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { arrived = true }
            }
            .onDisappear { arrived = false }
    }
}

extension View {
    func astralSurface() -> some View { modifier(AstralSurface()) }
}

extension Binding where Value: Equatable {
    @MainActor func astralFeedback() -> Binding<Value> {
        Binding(get: { self.wrappedValue }, set: { newValue in
            guard self.wrappedValue != newValue else { return }
            self.wrappedValue = newValue
            Task { @MainActor in Haptic.shared.feedback(.settings) }
        })
    }
}

struct AstralMenuIcon: View {
    let symbol: String
    @AppStorage("astral.accent") private var accent = "Violet"

    var body: some View {
        let tint = AstralPalette.color(accent)
        Image(systemName: symbol)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 32, height: 32)
            .background(tint.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct AstralTabKey: EnvironmentKey {
    static var defaultValue: Binding<taboptions>? { nil }
}

private struct AstralSearchPresentedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var astralSearchPresented: Bool {
        get { self[AstralSearchPresentedKey.self] }
        set { self[AstralSearchPresentedKey.self] = newValue }
    }

    var astralTab: Binding<taboptions>? {
        get { self[AstralTabKey.self] }
        set { self[AstralTabKey.self] = newValue }
    }
}

private struct AstralSearchButton: ViewModifier {
    @State private var showing = false
    @Environment(\.astralSearchPresented) private var alreadySearching
    @Environment(\.astralTab) private var tab

    func body(content: Content) -> some View {
        content.toolbar {
            if !alreadySearching {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showing = true } label: {
                        Label("Search Astral", systemImage: "magnifyingglass")
                    }
                    .keyboardShortcut("k", modifiers: .command)
                }
            }
        }
        .sheet(isPresented: $showing) {
            AstralSearchPanel().environment(\.astralTab, tab).environment(\.astralSearchPresented, true)
        }
    }
}

extension View {
    func astralSearch() -> some View { modifier(AstralSearchButton()) }
}

private struct AstralSearchPanel: View {
    @SceneStorage("astral.search.customize") private var pendingSearch = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.astralTab) private var tab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("lara.appearance.preview.v1") private var saved = Data()
    @AppStorage("showFMInTabs") private var filesVisible = true
    @State private var query = ""
    @State private var icon = AstralIcon.current
    @State private var showCredits = false
    @State private var showLogs = false

    private enum Page: String, CaseIterable, Identifiable {
        case device = "Device Information", storage = "Astral Storage"
        case studio = "Astral Studio", library = "Saved Layouts"
        case appearance = "Appearance & Accent", icons = "App Icon", feedback = "Haptics"
        case credits = "Developers & Credits", diagnostics = "Local Diagnostics"
        case logs = "Logs", files = "Files", settings = "Settings", home = "Home", customize = "Customize"

        var id: String { rawValue }
        var info: (symbol: String, keywords: String) {
            switch self {
            case .device: return ("info.circle.fill", "phone model hardware software ios build cpu cores memory ram uptime storage")
            case .storage: return ("internaldrive.fill", "disk space capacity free files cache documents data size")
            case .studio: return ("wand.and.stars", "layout preview edit grid columns rows dock glass tint")
            case .library: return ("square.stack.fill", "library presets designs favorites")
            case .appearance: return ("paintpalette.fill", "theme dark light oled black system color colour violet ocean rose mint amber rgb hex custom")
            case .icons: return ("app.fill", "alternate star event horizon orbital polaris logo")
            case .feedback: return ("waveform", "vibration strength feedback settings favorites light medium heavy")
            case .credits: return ("person.2.fill", "about github team jrapf32 alexander124234 contributors roooot 0xjohnny wh1te4ever duy tran appinstallerios jailbreak.party lunginspector jurre neon skadz hxhlb leminlimez stas")
            case .diagnostics: return ("chart.bar.fill", "reports crashes metrics")
            case .logs: return ("terminal", "console session messages")
            case .files: return ("folder.fill", "file manager folders browser")
            case .settings: return ("gearshape.fill", "version updates release github preferences display mode recursive search file manager tabs log dividers")
            case .home: return ("wrench.and.screwdriver.fill", "dashboard battery charging shortcuts uptime")
            case .customize: return ("slider.horizontal.3", "customization themes tweaks favorites cylinder gravity snow")
            }
        }
    }

    private func matches(_ text: String) -> Bool {
        query.split(whereSeparator: { $0.isWhitespace }).allSatisfy {
            text.localizedStandardContains(String($0))
        }
    }

    private var results: [Page] {
        Page.allCases.filter { page in
            matches(page.rawValue + " " + page.info.keywords)
        }.sorted { lhs, rhs in
            let left = lhs.rawValue.localizedStandardContains(query)
            let right = rhs.rawValue.localizedStandardContains(query)
            return left && !right
        }
    }

    var body: some View {
        let pages = results
        let layouts = AstralPresetIndex.names(in: saved).filter { matches($0) }
        let custom: [AppearancePage.Match] = query.isEmpty ? [] : (AppearancePage.results(query, version: doubleSystemVersion()) ?? [])
        return NavigationStack {
            List {
                if pages.isEmpty && layouts.isEmpty && custom.isEmpty {
                    Label("No matching screens or layouts", systemImage: "magnifyingglass")
                    Button("Clear search") { query = "" }
                }
                if !pages.isEmpty {
                    Section("Screens") {
                        ForEach(pages) { page in result(page) }
                    }
                }
                if !layouts.isEmpty {
                    Section("Saved layouts") {
                        ForEach(layouts, id: \.self) { name in
                            NavigationLink { AppearanceWorkbench(preset: name) } label: {
                                AstralRow(name, "square.grid.3x3.fill")
                            }
                        }
                    }
                }
                if !custom.isEmpty {
                    Section("In Customize") {
                        ForEach(custom) { match in
                            Button {
                                pendingSearch = match.page.rawValue
                                open(.tweaks)
                            } label: {
                                AstralRow(match.page.rawValue, match.page.menuSymbol,
                                          detail: match.detail.isEmpty ? "Open Customize" : match.detail)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .astralSurface()
            .navigationTitle("Search Astral")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Screens, settings and layouts")
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: pages)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showCredits) { CreditsView() }
            .sheet(isPresented: $showLogs) { LogsView(logger: globallogger) }
        }
    }

    private func open(_ destination: taboptions) {
        tab?.wrappedValue = destination
        dismiss()
    }

    @ViewBuilder private func result(_ page: Page) -> some View {
        switch page {
        case .home, .files, .customize, .settings, .logs, .credits:
            Button {
                switch page {
                case .home: open(.applying)
                case .files: open(filesVisible ? .files : .settings)
                case .customize: open(.tweaks)
                case .settings: open(.settings)
                case .credits: showCredits = true
                case .logs: showLogs = true
                default: break
                }
            } label: {
                AstralRow(page.rawValue, page.info.symbol,
                          detail: page == .files && !filesVisible ? "Hidden • Open Settings" : nil)
            }
            .buttonStyle(.plain)
        default:
            NavigationLink {
                switch page {
                case .device: DeviceInformationView()
                case .storage: LaraStorageView()
                case .feedback: HapticSettingsView()
                case .studio: AppearanceWorkbench()
                case .library: AstralLibrary()
                case .diagnostics: DiagnosticsSummary()
                case .icons: AstralIconPicker(selected: $icon)
                case .appearance: AstralAppearancePage()
                default: EmptyView()
                }
            } label: {
                AstralRow(page.rawValue, page.info.symbol)
            }
        }
    }
}

private struct AstralAppearancePage: View {
    @AppStorage("astral.theme") private var theme = "System"
    @AppStorage("astral.accent") private var accent = "Violet"
    var body: some View {
        Form {
            Picker("Appearance", selection: $theme.astralFeedback()) {
                ForEach(["System", "Light", "Dark", "OLED Black"], id: \.self) { Text($0).tag($0) }
            }
            AstralSwatches(selection: $accent.astralFeedback())
        }
        .astralSurface()
        .navigationTitle("Appearance")
    }
}

private struct AstralRGB {
    var red: Int
    var green: Int
    var blue: Int

    init?(hex: String) {
        var digits = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.first == "#" { digits.removeFirst() }
        guard digits.count == 6, digits.allSatisfy({ $0.isHexDigit }),
              let value = Int(digits, radix: 16) else { return nil }
        red = value >> 16
        green = (value >> 8) & 255
        blue = value & 255
    }

    var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }
    var color: Color { Color(.sRGB, red: Double(red)/255, green: Double(green)/255, blue: Double(blue)/255) }
}

private struct AstralColorEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: AstralRGB
    @State private var text: String
    let save: (String) -> Void

    init(initial: String, save: @escaping (String) -> Void) {
        let value = AstralRGB(hex: initial) ?? AstralRGB(hex: "#8B5CF6")!
        _draft = State(initialValue: value)
        _text = State(initialValue: value.hex)
        self.save = save
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    RoundedRectangle(cornerRadius: 18).fill(draft.color)
                        .frame(height: 88)
                        .overlay { RoundedRectangle(cornerRadius: 18).stroke(.secondary.opacity(0.3)) }
                        .accessibilityHidden(true)
                    TextField("#8B5CF6", text: $text)
                        .font(.body.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .accessibilityLabel("Hex color")
                        .onChange(of: text) { input in
                            if let rgb = AstralRGB(hex: input) { draft = rgb }
                        }
                    if AstralRGB(hex: text) == nil {
                        Text("Enter six hexadecimal digits, such as #8B5CF6.").font(.footnote).foregroundStyle(.secondary)
                    }
                } header: { Text("HEX") }
                Section("RGB") {
                    channel("Red", \.red, .red)
                    channel("Green", \.green, .green)
                    channel("Blue", \.blue, .blue)
                }
            }
            .navigationTitle("Custom accent")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let value = AstralRGB(hex: text) else { return }
                        save(value.hex)
                        dismiss()
                    }
                    .disabled(AstralRGB(hex: text) == nil)
                }
            }
        }
        .tint(Color.primary)
    }

    private func channel(_ name: String, _ key: WritableKeyPath<AstralRGB, Int>, _ color: Color) -> some View {
        let binding = Binding<Int>(
            get: { draft[keyPath: key] },
            set: { newValue in
                var next = draft
                next[keyPath: key] = newValue
                draft = next
                text = next.hex
            })
        return VStack {
            Stepper("\(name)  \(binding.wrappedValue)", value: binding, in: 0...255)
                .monospacedDigit()
            Slider(value: Binding(get: { Double(binding.wrappedValue) },
                                  set: { binding.wrappedValue = Int($0.rounded()) }),
                   in: 0...255, step: 1)
                .tint(color)
                .accessibilityLabel(Text(name))
        }
    }
}

@MainActor
private final class AstralReleaseChecker: ObservableObject {
    @Published private(set) var latest = UserDefaults.standard.string(forKey: "astral.release.tag") ?? ""
    @Published private(set) var checked = UserDefaults.standard.double(forKey: "astral.release.checked")
    @Published private(set) var busy = false
    @Published private(set) var failure: String?
    @Published private(set) var banner: String?
    private var request: Task<Void, Never>?
    private var opened = false

    func updatePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            guard !opened else { return }
            opened = true
            refresh()
        case .background:
            opened = false
            request?.cancel()
            request = nil
            busy = false
            banner = nil
        default:
            break
        }
    }

    func refresh() {
        guard !busy else { return }
        banner = nil
        busy = true
        request = Task { await self.check() }
    }

    private struct Release: Decodable {
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
    }

    private func version(_ input: String) -> [Int]? {
        let pieces = (input.lowercased().hasPrefix("v") ? String(input.dropFirst()) : input)
            .split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(pieces.count) else { return nil }
        var values = [Int]()
        for part in pieces {
            guard !part.isEmpty, part.allSatisfy({ $0.isNumber }), let number = Int(part) else { return nil }
            values.append(number)
        }
        while values.count < 3 { values.append(0) }
        return values
    }

    var status: String {
        guard let remote = version(latest), let local = version(AppInfo.appVersion) else {
            return latest.isEmpty ? "Check for updates" : "Latest release: \(latest)"
        }
        if local.lexicographicallyPrecedes(remote) { return "Update available · \(latest)" }
        return local == remote ? "Up to date" : "Ahead of the latest release"
    }

    @MainActor private func check() async {
        defer { if !Task.isCancelled { busy = false } }
        guard !Task.isCancelled, let url = URL(string: "https://api.github.com/repos/jrapf32/Astral/releases/latest") else { return }
        failure = nil
        do {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Astral-Version-Check", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                failure = "GitHub could not provide a release. Try again later."
                return
            }
            let release = try JSONDecoder().decode(Release.self, from: data)
            guard !release.draft, !release.prerelease, version(release.tag_name) != nil else {
                failure = "No comparable stable release was found."
                return
            }
            latest = release.tag_name
            checked = Date().timeIntervalSince1970
            UserDefaults.standard.set(latest, forKey: "astral.release.tag")
            UserDefaults.standard.set(checked, forKey: "astral.release.checked")
            if let local = version(AppInfo.appVersion), let remote = version(latest),
               local.lexicographicallyPrecedes(remote) {
                banner = latest
            }
        } catch {
            if !Task.isCancelled { failure = "Couldn’t refresh. Check your connection and try again." }
        }
    }
}

struct AstralReleaseMonitor: ViewModifier {
    @Environment(\.scenePhase) private var phase
    @StateObject private var checker = AstralReleaseChecker()

    func body(content: Content) -> some View {
        content
            .environmentObject(checker)
            .onAppear { checker.updatePhase(phase) }
            .onChange(of: phase) { checker.updatePhase($0) }
    }
}

// Shared across windows for this process only. Relaunching resets Ignore.
@MainActor
private final class AstralUpdateSession: ObservableObject {
    static let shared = AstralUpdateSession()
    @Published var ignored = false
}

struct AstralUpdateHeader: View {
    @EnvironmentObject private var checker: AstralReleaseChecker
    @ObservedObject private var session = AstralUpdateSession.shared

    var body: some View {
        if !session.ignored, let tag = checker.banner {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    summary.fixedSize(horizontal: true, vertical: false)
                    Spacer(minLength: 0)
                    ignoreButton.fixedSize()
                }
                VStack(alignment: .leading, spacing: 0) {
                    summary
                    ignoreButton
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .textCase(nil)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
            .padding(.bottom, 6)
            .accessibilityIdentifier("astral.update.\(tag)")
        }
    }

    private var summary: some View {
        HStack(spacing: 8) {
            Image(systemName: "arrow.up.circle.fill")
                .font(.title3)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Update available").font(.subheadline.bold()).foregroundStyle(.primary)
                Text("\(checker.latest) · Installed \(AppInfo.appVersion)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var ignoreButton: some View {
        Button { session.ignored = true } label: {
            Text("Ignore").font(.subheadline.weight(.semibold))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityHint("Hides update notices until Astral fully closes.")
    }
}

private struct AstralReleaseStatus: View {
    @EnvironmentObject private var checker: AstralReleaseChecker

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                AstralMenuIcon(symbol: "arrow.triangle.2.circlepath")
                VStack(alignment: .leading, spacing: 4) {
                    Text(checker.busy ? "Checking GitHub…" : (checker.failure == nil ? checker.status : "Update check unavailable")).font(.subheadline.weight(.semibold))
                    Text("Installed \(AppInfo.appVersion)" + (checker.latest.isEmpty ? "" : " · GitHub \(checker.latest)"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if checker.busy {
                    ProgressView()
                } else {
                    Button("Check") { checker.refresh() }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Check for updates")
                }
            }
            if let failure = checker.failure {
                Text(failure).font(.caption).foregroundStyle(.secondary)
            }
            if checker.checked > 0 {
                Text("Last checked \(Date(timeIntervalSince1970: checker.checked).formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Compares version numbers only. Development branches can differ from public releases.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }
}
