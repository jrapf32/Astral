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
    @SceneStorage("astral.search.customize") private var pendingSearch = ""
    @AppStorage("lara.appearance.favorites.v1") private var savedFavorites = ""
    @AppStorage("astral.recent.customizations") private var recentIDs = ""
    @State private var managingFavorites = false

    private var recent: [AppearancePage] { AppearanceFavorites(recentIDs).pages }

    private var favorites: AppearanceFavorites { AppearanceFavorites(savedFavorites) }

    private func acceptSearch() {
        guard !pendingSearch.isEmpty else { return }
        query = pendingSearch
        pendingSearch = ""
    }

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
                    if !recent.isEmpty {
                        Section {
                            ForEach(recent) { page in
                                pageRow(page, detail: "")
                            }
                        } header: {
                            HStack {
                                Text("Recently used")
                                Spacer()
                                Button("Clear") { recentIDs = "" }
                                    .textCase(nil)
                                    .accessibilityLabel("Clear recently used customizations")
                            }
                        }
                    }
                    if !favorites.pages.isEmpty {
                        Section("Favorites") {
                            ForEach(favorites.pages) { page in
                                pageRow(page, detail: "")
                            }
                        }
                    }
                    Section {
                        NavigationLink { AppearanceWorkbench() } label: {
                            AstralRow("Astral Studio", "wand.and.stars", detail: "Grid, dock and color")
                        }
                        NavigationLink { AstralLibrary() } label: {
                            AstralRow("Saved Layouts", "square.stack.fill")
                        }
                    }
                    Section(header: HeaderLabel(text: "Tweak Loader", icon: "slider.horizontal.3")) {
                        NavigationLink(destination: LaraLoaderScreen().astralRecent(.loader)) { AstralRow("Manage Tweaks", "slider.horizontal.3") }
                            .accessibilityIdentifier("tweakLoader")
                    }
                    deviceTools.disabled(!mgr.dsready)
                }
            }
            .astralSurface()
            .navigationTitle("Customize")
            .onAppear { acceptSearch() }
            .onChange(of: pendingSearch) { _ in acceptSearch() }
            .astralSearch()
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
                                        AstralMenuIcon(symbol: page.menuSymbol)
                                        Text(page.rawValue).foregroundStyle(.primary)
                                        Spacer()
                                        Image(systemName: selected ? "star.fill" : "star")
                                            .foregroundStyle(selected ? Color.orange : Color.secondary)
                                    }.contentShape(Rectangle())
                                }
                                .accessibilityValue(selected ? "Favorite" : "Not a favorite")
                            }
                        } footer: {
                            Text("Selected screens appear at the top of Customize in the order you add them.")
                        }
                    }
                    .astralSurface()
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
                destination(for: page).astralRecent(page)
            } label: {
                AstralMenuIcon(symbol: page.menuSymbol)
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
                    NavigationLink(destination: RemoteView(mgr: mgr)) { AstralRow("RemoteCall Customizer", "rectangle.3.group") }
                        .disabled(!mgr.rcready)
                    NavigationLink(destination: LiquidGlassView().astralRecent(.glass)) { AstralRow("Liquid Glass", "drop.fill") }
                        .disabled(!mgr.vfsready)
                    NavigationLink(destination: SpringBoardView(mgr: mgr).astralRecent(.springboard)) { AstralRow("SpringBoard Customizer", "house.fill") }
                        .disabled(!mgr.vfsready)
                }
                
                Section(header: HeaderLabel(text: "Lock Screen", icon: "lock")) {
                    NavigationLink(destination: PasscodeView(mgr: mgr).astralRecent(.passcode)) { AstralRow("Passcode Theme", "lock.fill") }
                        .disabled(!mgr.sbxready)
                }
                
                Section(header: HeaderLabel(text: "Apps", icon: "app")) {
                    NavigationLink(destination: CardView()) { AstralRow("Card Overwrite", "creditcard.fill") }
                        .disabled(!mgr.vfsready)
                    NavigationLink(destination: DecryptView()) { AstralRow("App Decrypt", "app.fill") }
                        .disabled(!mgr.sbxready)
                    NavigationLink(destination: AppsView()) { AstralRow("3 App Bypass", "square.stack.3d.up.fill") }
                        .disabled(!mgr.sbxready)
                    NavigationLink(destination: WhitelistView()) { AstralRow("Unblacklist", "checkmark.shield.fill") }
                        .disabled(!mgr.sbxready)
                    NavigationLink(destination: JitView()) { AstralRow("JIT Enabler", "bolt.fill") }
                        .disabled(!mgr.sbxready)
                }
                
                Section(header: HeaderLabel(text: "User Interface", icon: "eye")) {
                    NavigationLink(destination: dirtyZeroView()) { AstralRow("dirtyZero", "sparkles") }
                        .disabled(!mgr.vfsready)
                    NavigationLink(destination: ShowHiddenIconsView(mgr: mgr).astralRecent(.icons)) { AstralRow("Show Hidden Icons", "eye.fill") }
                        .disabled(!mgr.sbxready && !mgr.vfsready)
                    NavigationLink(destination: GestaltView(mgr: mgr)) { AstralRow("MobileGestalt", "iphone") }
                        .disabled(!mgr.sbxready)
                    NavigationLink(destination: FontPicker(mgr: mgr).astralRecent(.fonts)) { AstralRow("Font Overwrite", "textformat") }
                        .disabled(!mgr.vfsready)
                    NavigationLink(destination: SystemColor(mgr: mgr).astralRecent(.colors)) { AstralRow("SystemColor Patcher", "paintpalette.fill") }
                        .disabled(!mgr.sbxready || !mgr.vfsready)
                }
                
                Section(header: HeaderLabel(text: "System", icon: "gear")) {
                    NavigationLink(destination: VarCleanView()) { AstralRow("VarClean", "trash.fill") }
                        .disabled(!mgr.sbxready)
                    NavigationLink(destination: CustomView(mgr: mgr)) { AstralRow("Custom Overwrite", "doc.fill") }
                        .disabled(!mgr.vfsready)
                    NavigationLink(destination: OTAView(mgr: mgr)) { AstralRow("OTA Updates", "arrow.down.circle.fill") }
                    NavigationLink(destination: ScreenTimeView(mgr: mgr)) { AstralRow("Screen Time", "hourglass") }
                }
                
                Section(header: HeaderLabel(text: "Broken", icon: "exclamationmark.triangle.fill")) {
                    NavigationLink(destination: DarkBoardExploreView(previewOnly: true).astralRecent(.darkBoard)) { AstralRow("DarkBoard", "moon.stars.fill") }
                }
                
                NavigationLink(destination: ToolsView()) { AstralRow("Extra Tools", "wrench.and.screwdriver.fill") }
    }
}

extension AppearancePage {
    var menuSymbol: String {
        switch self {
        case .darkBoard: return "moon.stars.fill"
        case .preview: return "wand.and.stars"
        case .loader: return "slider.horizontal.3"
        case .glass: return "drop.fill"
        case .springboard: return "house.fill"
        case .passcode: return "lock.fill"
        case .remote: return "rectangle.3.group"
        case .icons: return "eye.fill"
        case .fonts: return "textformat"
        case .colors: return "paintpalette.fill"
        }
    }
}

private struct AstralRecentPage: ViewModifier {
    let page: AppearancePage
    @AppStorage("astral.recent.customizations") private var stored = ""

    func body(content: Content) -> some View {
        content.onAppear {
            let previous = AppearanceFavorites(stored).pages.filter { $0 != page }
            let updated = ([page] + previous).prefix(5).map(\.rawValue).joined(separator: "|")
            if stored != updated { stored = updated }
        }
    }
}

extension View {
    func astralRecent(_ page: AppearancePage) -> some View {
        modifier(AstralRecentPage(page: page))
    }
}
