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
    @AppStorage("lara.appearance.favorites.v1") private var savedFavorites = ""
    @State private var managingFavorites = false

    private var favorites: AppearanceFavorites { AppearanceFavorites(savedFavorites) }

    private func toggleFavorite(_ page: AppearancePage) {
        var updated = favorites
        updated.toggle(page)
        savedFavorites = updated.stored
        Haptic.shared.feedback(.favorites)
    }
    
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
                                pageRow(match.page, detail: match.detail)
                            }
                        }
                    }
                } else {
                    if !favorites.pages.isEmpty {
                        Section("Favorites") {
                            ForEach(favorites.pages) { page in
                                pageRow(page, detail: "")
                            }
                        }
                    }
                    Section {
                        NavigationLink {
                            DarkBoardExploreView(previewOnly: true)
                        } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("DarkBoard").font(.headline)
                                    Text("Browse icon theme previews").font(.subheadline).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "square.grid.2x2")
                            }
                        }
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
            .sheet(isPresented: $managingFavorites) {
                NavigationStack {
                    List {
                        Section {
                            ForEach(AppearancePage.allCases) { page in
                                let selected = favorites.pages.contains(page)
                                Button {
                                    toggleFavorite(page)
                                } label: {
                                    HStack {
                                        Text(page.rawValue).foregroundStyle(.primary)
                                        Spacer()
                                        Image(systemName: selected ? "star.fill" : "star")
                                            .foregroundStyle(selected ? Color.orange : Color.secondary)
                                    }.contentShape(Rectangle())
                                }
                                .accessibilityValue(selected ? "Favorite" : "Not a favorite")
                            }
                        } footer: {
                            Text("Selected screens appear at the top of Tweaks in the order you add them.")
                        }
                    }
                    .navigationTitle("Favorites")
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { managingFavorites = false }
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { managingFavorites = true } label: {
                        Image(systemName: favorites.pages.isEmpty ? "star" : "star.fill")
                    }
                    .accessibilityLabel("Manage favorites")
                }
                if selectedlogsdisplaymode == .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { mgr.showLogs = true } label: {
                            Image(systemName: "terminal")
                        }
                        .accessibilityLabel("Show logs")
                    }
                }
            }
        }
    }

    private func pageRow(_ page: AppearancePage, detail: String) -> some View {
        let enabled = available(page)
        let pinned = favorites.pages.contains(page)
        return HStack {
            Button { toggleFavorite(page) } label: {
                Image(systemName: pinned ? "star.fill" : "star")
                    .foregroundStyle(pinned ? Color.orange : Color.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel((pinned ? "Remove favorite, " : "Add favorite, ") + page.rawValue)
            NavigationLink {
                destination(for: page)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(page.rawValue)
                    if !detail.isEmpty {
                        Text(detail).font(.subheadline).foregroundStyle(.secondary)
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

    private func available(_ page: AppearancePage) -> Bool {
        switch page {
        case .preview, .loader, .darkBoard: return true
        case .remote: return mgr.dsready && mgr.rcready
        case .glass, .springboard, .fonts: return mgr.dsready && mgr.vfsready
        case .passcode: return mgr.dsready && mgr.sbxready
        case .icons: return mgr.dsready && (mgr.sbxready || mgr.vfsready)
        case .colors: return mgr.dsready && mgr.sbxready && mgr.vfsready
        }
    }

    @ViewBuilder private func destination(for page: AppearancePage) -> some View {
        switch page {
        case .darkBoard: DarkBoardExploreView(previewOnly: true)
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
                
                NavigationLink("Extra Tools", destination: ToolsView())
    }
}
