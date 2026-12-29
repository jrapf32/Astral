//
//  TweaksView.swift
//  lara
//
//  Created by lunginspector on 5/3/26.
//

import SwiftUI

struct TweaksView: View {
    @AppStorage("logsdisplaymode") private var selectedlogsdisplaymode: logsdisplaymode = .toolbar
    @ObservedObject var mgr: laramgr
    @State private var query = ""
    
    var body: some View {
        NavigationStack {
            List {
                if let matches = AppearancePage.results(query, version: doubleSystemVersion()) {
                    if matches.isEmpty {
                        Section {
                            Label("No matching customization settings", systemImage: "magnifyingglass")
                            Button("Clear search") { query = "" }
                        }
                    } else {
                        Section("Customization") {
                            ForEach(matches) { match in
                                let enabled = available(match.page)
                                NavigationLink {
                                    destination(for: match.page)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(match.page.rawValue)
                                        if !match.detail.isEmpty {
                                            Text(match.detail).font(.subheadline).foregroundStyle(.secondary)
                                        }
                                        if !enabled {
                                            Label("Currently unavailable", systemImage: "lock")
                                                .font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .disabled(!enabled)
                            }
                        }
                    }
                } else {
                    Section {
                        NavigationLink("Appearance previews") { AppearanceWorkbench() }
                        NavigationLink(destination: LaraLoaderScreen()) {
                            Label {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Tweak Loader").font(.headline)
                                    Text("Preview and manage Home Screen tweaks")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "slider.horizontal.3")
                            }
                            .frame(minHeight: 52)
                        }
                        .accessibilityIdentifier("tweakLoader")
                    }
                    deviceTools.disabled(!mgr.dsready)
                }
            }
            .navigationTitle("Tweaks")
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Search customization settings")
            .toolbar {
                if selectedlogsdisplaymode == .toolbar {
                    Button(action: {
                        mgr.showLogs = true
                    }) {
                        Image(systemName: "terminal")
                    }
                }
            }
        }
    }

    private func available(_ page: AppearancePage) -> Bool {
        switch page {
        case .preview, .loader: return true
        case .remote: return mgr.dsready && mgr.rcready
        case .glass, .springboard, .fonts: return mgr.dsready && mgr.vfsready
        case .passcode: return mgr.dsready && mgr.sbxready
        case .icons: return mgr.dsready && (mgr.sbxready || mgr.vfsready)
        case .colors: return mgr.dsready && mgr.sbxready && mgr.vfsready
        }
    }

    @ViewBuilder private func destination(for page: AppearancePage) -> some View {
        switch page {
        case .preview: AppearanceWorkbench()
        case .loader: LaraLoaderScreen()
        case .glass: LiquidGlassView()
        case .springboard: SpringBoardView(mgr: mgr)
        case .passcode: PasscodeView(mgr: mgr)
        case .remote: RemoteView(mgr: mgr)
        case .icons: ShowHiddenIconsView(mgr: mgr)
        case .fonts: FontPicker(mgr: mgr)
        case .colors: SystemColor(mgr: mgr)
        }
    }

    @ViewBuilder private var deviceTools: some View {
                Section(header: HeaderLabel(text: "SpringBoard", icon: "house")) {
                    NavigationLink("RemoteCall Customizer", destination: RemoteView(mgr: mgr))
                        .disabled(!mgr.rcready)
                    NavigationLink("Liquid Glass", destination: LiquidGlassView())
                        .disabled(!mgr.vfsready)
                    NavigationLink("SpringBoard Customizer", destination: SpringBoardView(mgr: mgr))
                        .disabled(!mgr.vfsready)
                }
                
                Section(header: HeaderLabel(text: "Lock Screen", icon: "lock")) {
                    NavigationLink("Passcode Theme", destination: PasscodeView(mgr: mgr))
                        .disabled(!mgr.sbxready)
                }
                
                Section(header: HeaderLabel(text: "Apps", icon: "app")) {
                    NavigationLink("Card Overwrite", destination: CardView())
                        .disabled(!mgr.vfsready)
                    NavigationLink("App Decrypt", destination: DecryptView())
                        .disabled(!mgr.sbxready)
                    NavigationLink("3 App Bypass", destination: AppsView())
                        .disabled(!mgr.sbxready)
                    NavigationLink("Unblacklist", destination: WhitelistView())
                        .disabled(!mgr.sbxready)
                    NavigationLink("JIT Enabler", destination: JitView())
                        .disabled(!mgr.sbxready)
                }
                
                Section(header: HeaderLabel(text: "User Interface", icon: "eye")) {
                    NavigationLink("dirtyZero", destination: dirtyZeroView())
                        .disabled(!mgr.vfsready)
                    NavigationLink("Show Hidden Icons", destination: ShowHiddenIconsView(mgr: mgr))
                        .disabled(!mgr.sbxready && !mgr.vfsready)
                    NavigationLink("MobileGestalt", destination: GestaltView(mgr: mgr))
                        .disabled(!mgr.sbxready)
                    NavigationLink("Font Overwrite", destination: FontPicker(mgr: mgr))
                        .disabled(!mgr.vfsready)
                    NavigationLink("SystemColor Patcher", destination: SystemColor(mgr: mgr))
                        .disabled(!mgr.sbxready || !mgr.vfsready)
                }
                
                Section(header: HeaderLabel(text: "System", icon: "gear")) {
                    NavigationLink("VarClean", destination: VarCleanView())
                        .disabled(!mgr.sbxready)
                    NavigationLink("Custom Overwrite", destination: CustomView(mgr: mgr))
                        .disabled(!mgr.vfsready)
                    NavigationLink("OTA Updates", destination: OTAView(mgr: mgr))
                    NavigationLink("Screen Time", destination: ScreenTimeView(mgr: mgr))
                }
                
                Section(header: HeaderLabel(text: "Broken", icon: "exclamationmark.triangle.fill")) {
                    NavigationLink("DarkBoard", destination: DarkBoardView())
                        .disabled(true)
                }
                
                NavigationLink("Extra Tools", destination: ToolsView())
    }
}
