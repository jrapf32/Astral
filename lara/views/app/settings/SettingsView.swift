//
//  SettingsView.swift
//  lara
//
//  Created by ruter on 29.03.26.
//

import SwiftUI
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
    @AppStorage("astral.theme") private var theme = "System"
    @AppStorage("astral.accent") private var accent = "Violet"
    @State private var appIcon = AstralIcon.current
    @EnvironmentObject var mgr: laramgr
    
    @AppStorage("selectedMethod") private var selectedMethod: method = .hybrid
    @AppStorage("keepAlive") private var keepAlive: Bool = false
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
                    Picker("Appearance", selection: $theme) {
                        ForEach(["System", "Light", "Dark", "OLED Black"], id: \.self) { option in
                            Text(option).tag(option)
                        }
                    }
                    .tint(AstralPalette.color(accent))
                    .id(accent)
                    AstralSwatches(selection: $accent)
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
                
                Section(header: HeaderLabel(text: "App", icon: "gearshape"), footer: Text("If keep alive is enabled, the app will continue running even if it is minimized.")) {
                    Toggle("Keep Alive", isOn: $keepAlive)
                        .onChange(of: keepAlive) { _ in
                            if keepAlive {
                                if !kaenabled { toggleka() }
                            } else {
                                if kaenabled { toggleka() }
                            }
                        }
                    NavigationLink {
                        HapticSettingsView()
                    } label: {
                        AstralRow("Haptics", "waveform")
                    }
                    NavigationLink("Local Diagnostics") { DiagnosticsSummary() }
                    Toggle("Disable Log Dividers", isOn: $loggerNoBS)
                    Picker("Logs Display", selection: $selectedlogdisplaymode) {
                        ForEach(logsdisplaymode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                }
                
                Section(header: HeaderLabel(text: "File Manager", icon: "folder"), footer: Text("Display Mode lets you change the way app folders get displayed in the file manager.")) {
                    Picker("Display Mode", selection: $selectedFMAppsDisplayMode) {
                        ForEach(fmAppsDisplayMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    Toggle("Recursive Search in File Manager", isOn: $fmRecursiveSearch)
                    Toggle("Show File Manager in Tabs", isOn: $showFMInTabs)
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


private enum AstralIcon: String, CaseIterable {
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
                            Image(icon.preview)
                                .resizable()
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                .accessibilityHidden(true)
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
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

enum AstralPalette {
    static let names = ["Violet", "Ocean", "Rose", "Mint", "Amber"]

    static func color(_ name: String) -> Color {
        switch name {
        case "Ocean": return .blue
        case "Rose": return .pink
        case "Mint": return .teal
        case "Amber": return .orange
        default: return Color(red: 0.545, green: 0.361, blue: 0.965)
        }
    }
}

private struct AstralSwatches: View {
    @Binding var selection: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LabeledContent("Accent Color", value: selection)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 44, maximum: 60), spacing: 6)], alignment: .leading) {
                ForEach(AstralPalette.names, id: \.self) { name in
                    Button {
                        selection = name
                    } label: {
                        Circle()
                            .fill(AstralPalette.color(name).gradient)
                            .frame(width: 32, height: 32)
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
                    .accessibilityLabel(Text(name))
                    .accessibilityAddTraits(selection == name ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, 5)
    }
}

struct AstralRow: View {
    let title: String
    let symbol: String
    @AppStorage("astral.accent") private var accent = "Violet"
    let detail: String?

    init(_ title: String, _ symbol: String, detail: String? = nil) {
        self.title = title
        self.symbol = symbol
        self.detail = detail
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(AstralPalette.color(accent).gradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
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
    @Environment(\.colorScheme) private var scheme
    @AppStorage("astral.theme") private var theme = "System"
    @AppStorage("astral.accent") private var accent = "Violet"

    func body(content: Content) -> some View {
        let base = Color(uiColor: .systemGroupedBackground)
        let tint = AstralPalette.color(accent)
        return content
            .scrollContentBackground(.hidden)
            .background {
                if theme == "OLED Black" {
                    Color.black.ignoresSafeArea()
                } else {
                    LinearGradient(colors: [tint.opacity(scheme == .dark ? 0.21 : 0.12), .clear, .clear],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                        .background(base)
                        .ignoresSafeArea()
                }
            }
            .accentColor(tint)
            .tint(tint)
    }
}

extension View {
    func astralSurface() -> some View { modifier(AstralSurface()) }
}
