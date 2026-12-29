public enum fileloc: String {
    case globalprefs = "/var/mobile/Library/Preferences/.GlobalPreferences.plist"
    case springboard = "/var/mobile/Library/Preferences/com.apple.springboard.plist"
    case coremotion = "/System/Library/PrivateFrameworks/CoreMotion.framework/CoreMotion"
    case airdrop = "/var/mobile/Library/Preferences/com.apple.sharingd.plist"
    case appstore = "/var/mobile/Library/Preferences/com.apple.appstored.plist"
    case backboardd = "/var/mobile/Library/Preferences/com.apple.backboardd.plist"
    case notes = "/var/mobile/Library/Preferences/com.apple.mobilenotes.plist"
    case pasteboard = "/var/mobile/Library/Preferences/com.apple.Pasteboard.plist"
}
import SwiftUI
import UIKit

extension Palette {
    var color: Color {
        switch self {
        case .lagoon: return Color(red: 0.04, green: 0.65, blue: 0.60)
        case .violet: return .indigo
        case .ember: return .orange
        case .rose: return .pink
        case .blue: return .blue
        }
    }
    var wash: LinearGradient {
        LinearGradient(colors: [color, color.mixShade, Color(red: 0.04, green: 0.06, blue: 0.15)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
private extension Color {
    var mixShade: Color { self.opacity(0.65) }
}

enum Level: String, CaseIterable { case info = "Info", warning = "Warning", error = "Error" }
struct Event: Identifiable {
    let id = UUID()
    let date = Date()
    let text: String
    let level: Level
}

@MainActor final class Studio: ObservableObject {
    @Published var config: Preferences {
        didSet {
            if let data = try? JSONEncoder().encode(config) {
                UserDefaults.standard.set(data, forKey: "studio.settings")
            }
        }
    }
    @Published var recent: [Screen] = []
    @Published var events: [Event] = []
    init() {
        let defaults = UserDefaults.standard
        let data = defaults.data(forKey: "studio.settings")
        let restored = data.flatMap { try? Preferences.decode($0) }
        config = restored ?? Preferences()
        recent = Array((defaults.stringArray(forKey: "studio.recent") ?? []).compactMap(Screen.init(rawValue:)).prefix(5))
        record("Lara opened")
        if data != nil && restored == nil { record("Could not read previous settings", .warning) }
    }
    func record(_ text: String, _ level: Level = .info) {
        events.insert(Event(text: text, level: level), at: 0)
        if events.count > 200 { events.removeLast() }
    }
    func visit(_ screen: Screen) {
        guard recent.first != screen else { return }
        recent = [screen] + Array(recent.filter { $0 != screen }.prefix(4))
        UserDefaults.standard.set(recent.map(\.rawValue), forKey: "studio.recent")
        record("Opened " + screen.rawValue)
    }
    func feedback() {
        guard config.feedback else { return }
        let style: UIImpactFeedbackGenerator.FeedbackStyle = config.strength == "heavy" ? .heavy : config.strength == "medium" ? .medium : .light
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
    func pin(_ screen: Screen) {
        config.toggle(screen)
        if config.favoriteFeedback { feedback() }
        record((config.pins.contains(screen) ? "Pinned " : "Unpinned ") + screen.rawValue)
    }
}

enum Area: String, CaseIterable, Identifiable {
    case home = "Home", customize = "Tweaks", library = "Library", files = "Files", settings = "Settings"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .home: return "house"
        case .customize: return "slider.horizontal.3"
        case .library: return "square.stack.3d.up"
        case .files: return "folder"
        case .settings: return "gearshape"
        }
    }
}

@main struct LaraUIApp: App {
    @StateObject private var studio = Studio()
    init() { LocalDiagnostics.register() }
    var body: some Scene {
        WindowGroup {
            StudioRoot()
                .environmentObject(studio)
                .environment(\.pocketPosterAvailable, false)
                .tint(studio.config.accent.color)
                .preferredColorScheme(studio.config.mode == .system ? nil : studio.config.mode == .light ? .light : .dark)
        }
    }
}

struct StudioRoot: View {
    @Environment(\.horizontalSizeClass) private var size
    @State private var current = Area.home
    var body: some View {
        if size == .regular && UIDevice.current.userInterfaceIdiom == .pad {
            NavigationSplitView {
                List(Area.allCases, selection: Binding<Area?>(get: { current }, set: { current = $0 ?? .home })) { item in
                    Label(item.rawValue, systemImage: item.symbol).tag(item)
                }.navigationTitle("Lara")
            } detail: {
                AreaView(area: current).id(current)
            }
        } else {
            TabView(selection: $current) {
                ForEach(Area.allCases) { item in
                    AreaView(area: item)
                        .tabItem { Label(item.rawValue, systemImage: item.symbol) }
                        .tag(item)
                }
            }
        }
    }
}

struct AreaView: View {
    let area: Area
    @EnvironmentObject private var studio: Studio
    @State private var search = ""
    var body: some View {
        NavigationStack {
            Group {
                if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    List {
                        let matches = Screen.matching(search)
                        if matches.isEmpty { ContentUnavailableView.search(text: search) }
                        ForEach(matches) { screen in StudioLink(screen: screen) }
                    }
                } else {
                    switch area {
                    case .home: Dashboard()
                    case .files: LaraFileExplorer()
                    case .customize:
                        List {
                            Section {
                                Label("Preview only · No system changes", systemImage: "eye")
                                    .font(.footnote).foregroundStyle(.secondary)
                                StudioLink(screen: .run)
                                NavigationLink("Appearance previews", value: Screen.layout)
                            }
                            pages("Tweak Loader", [.loader])
                            pages("SpringBoard", [.remote, .glass, .spring])
                            pages("Lock Screen", [.passcode])
                            pages("Apps", [.card, .decrypt, .limit, .unblock, .jit])
                            pages("User Interface", [.zero, .hidden, .gestalt, .fonts, .colors])
                            pages("System", [.clean, .custom, .ota, .time])
                            pages("Tools", [.tools, .darkboard])
                        }
                    case .library:
                        List {
                            ThemeStrip()
                            Pins()
                            PresetRows()
                            pages("Manage", [.backup])
                        }
                    case .settings:
                        List {
                            pages("Personalization", [.appearance, .icons, .haptics])
                            pages("Data", [.backup, .log])
                            pages("About", [.device, .diagnostics])
                            Section {
                                LabeledContent("Lara UI", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                            }
                        }
                    }
                }
            }
            .navigationTitle(area.rawValue)
            .searchable(text: $search, prompt: "Search Lara settings")
            .navigationDestination(for: Screen.self) { screen in
                Group {
                    switch screen {
                    case .layout: LayoutEditor()
                    case .themes: List { ThemeStrip(); StudioLink(screen: .layout) }
                    case .presets: List { PresetRows(); StudioLink(screen: .layout) }
                    case .device: DeviceInformationView()
                    case .diagnostics: DiagnosticsSummary()
                    case .log: List { EventRows() }
                    case .appearance: StyleSettings()
                    case .icons: IconSettings()
                    case .haptics: FeedbackSettings()
                    case .backup: BackupView()
                    case .run: RunPreview()
                    case .loader: LaraLoaderScreen()
                        .environmentObject(studio)
                        .tint(studio.config.accent.color)
                    case .darkboard: DarkBoardRealView()
                    case .passcode: PasscodeView()
                    case .glass: TweakPreview(screen: .glass)
                    case .fonts: FontPicker()
                    case .colors: SystemColor()
                    case .gestalt: TweakPreview(screen: .gestalt)
                    case .decrypt: DecryptView()
                    case .jit: JitView()
                    case .ota: OTAView()
                    case .time: ScreenTimeView()
                    case .clean: VarCleanView()
                    case .unblock: WhitelistView()
                    case .hidden: ShowHiddenIconsView()
                    case .zero: TweakPreview(screen: .zero)
                    case .remote: TweakPreview(screen: .remote)
                    case .spring: TweakPreview(screen: .spring)
                    case .card: CardView()
                    case .custom: CustomView()
                    case .limit: AppsView()
                    case .tools: ToolsView()
                    default: TweakPreview(screen: screen)
                    }
                }
                .navigationTitle(screen.rawValue)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { PinButton(screen: screen) }
                }
                .onAppear { studio.visit(screen) }
            }
        }
        .modifier(BlackCanvas(oled: studio.config.mode == .oled))
    }

    private func pages(_ title: String, _ screens: [Screen]) -> some View {
        Section(title) { ForEach(screens) { StudioLink(screen: $0) } }
    }
}

struct BlackCanvas: ViewModifier {
    let oled: Bool
    func body(content: Content) -> some View {
        content.scrollContentBackground(oled ? .hidden : .automatic)
            .background(oled ? Color.black.ignoresSafeArea() : Color.clear.ignoresSafeArea())
    }
}

struct StudioLink: View {
    let screen: Screen
    var body: some View {
        NavigationLink(value: screen) { Label(screen.rawValue, systemImage: screen.symbol) }
    }
}

struct PinButton: View {
    @EnvironmentObject private var studio: Studio
    let screen: Screen
    var body: some View {
        let pinned = studio.config.pins.contains(screen)
        Button { studio.pin(screen) } label: {
            Image(systemName: pinned ? "star.fill" : "star").symbolEffect(.bounce, value: pinned)
        }
        .accessibilityLabel(pinned ? "Remove from favorites" : "Add to favorites")
    }
}

struct Pins: View {
    @EnvironmentObject private var studio: Studio
    var body: some View {
        Section("Favorites") {
            if studio.config.pins.isEmpty { Text("Tap the star on a settings page to pin it.").foregroundStyle(.secondary) }
            ForEach(studio.config.pins) { page in
                StudioLink(screen: page).swipeActions {
                    Button("Unpin") { studio.pin(page) }.tint(.orange)
                }
            }
        }
    }
}

// Compatibility stubs (also in Compatibility.swift) so they are always in the main module
public func doubleSystemVersion() -> Double {
    let ver = ProcessInfo.processInfo.operatingSystemVersion
    // Legacy UI thresholds use decimal literals such as 18.1.
    return Double("\(ver.majorVersion).\(ver.minorVersion)") ?? Double(ver.majorVersion)
}

public struct HeaderLabel: View {
    var text: String
    var icon: String
    public init(text: String, icon: String) {
        self.text = text
        self.icon = icon
    }
    public var body: some View {
        Label(text, systemImage: icon)
            .font(.headline)
    }
}

public final class Alertinator: Sendable {
    public static let shared = Alertinator()

    public func alert(title: String, body: String, showCancel: Bool = true) {
        present(title: title, body: body, showCancel: showCancel, actionLabel: "OK", action: nil)
    }

    public func alert(title: String, body: String, showCancel: Bool = true,
                      actionLabel: String = "OK", action: @escaping @MainActor () -> Void) {
        present(title: title, body: body, showCancel: showCancel, actionLabel: actionLabel, action: action)
    }

    private func present(title: String, body: String, showCancel: Bool,
                         actionLabel: String, action: (@MainActor () -> Void)?) {
        DispatchQueue.main.async {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard var presenter = scenes.filter({ $0.activationState == .foregroundActive })
                .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else { return }
            while let next = presenter.presentedViewController { presenter = next }
            let dialog = UIAlertController(title: title, message: body, preferredStyle: .alert)
            if showCancel && action != nil {
                dialog.addAction(UIAlertAction(title: "Cancel", style: .cancel))
            }
            dialog.addAction(UIAlertAction(title: actionLabel, style: .default) { _ in action?() })
            presenter.present(dialog, animated: true)
        }
    }
}

public class laramgr: ObservableObject {
    public static let shared = laramgr()

    // Status flags used by many views
    @Published public var dsready = false
    @Published public var vfsready = false
    @Published public var sbxready = false
    @Published public var rcready = false
    public var rcrunning = false
    public var eu = false
    public class SBProcStub {
    public var isBroken = false
}
public var sbProc: SBProcStub? = SBProcStub()
    public var eligibilitystate: [String: Any] = [:]

    public func respring() {
        logmsg("Respring is not available in this UI build (stub)")
    }
    public func logmsg(_ msg: String) { print(msg) }

    public func lara_overwritefile(target: String, data: Data) -> (ok: Bool, error: String?, message: String?) {
        return (false, "Not implemented in UI build", "Not implemented in UI build")
    }

    public func lara_overwritefile(target: String, source: String) -> (ok: Bool, error: String?, message: String?) {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: source)) else {
            return (false, "Could not read source file", "Could not read source file")
        }
        return lara_overwritefile(target: target, data: data)
    }

    public func vfsoverwritefromlocalpath(_ src: String, _ dst: String) -> (ok: Bool, error: String?) {
        return (false, "Not implemented in UI build")
    }

    public func vfsoverwritewithdata(target: String, data: Data) -> Bool {
        return false
    }

    public func vfszeropage(at path: String, dumb: Bool) -> Bool {
        return false
    }

    public func setplistvalue(path: String, key: (key: String, value: Any?), force: Bool = false) -> (ok: Bool, message: String) {
        return (false, "Not implemented in UI build")
    }

    public func rcinitDaemon() {}
    public func rcinit() {}
    public func rcinit(process: String, migbypass: Bool, completion: @escaping (Bool) -> Void) {
        completion(false)
    }
    public func rccall(_ sel: String, _ args: [Any] = []) -> Any? { nil }
    public func vfsread(_ path: String) -> Data? { nil }
    public func getplistvalue(path: String, key: String) -> (ok: Bool, value: Any?) { (false, nil) }
    public func fileExists(_ path: String) -> Bool { false }
    public func removeItem(_ path: String) -> Bool { false }
    public func apfsown(_ path: String) -> Bool { false }
    public func sbxissuetoken(extClass: String, path: String) -> String? {
        guard sbxready else {
            logmsg("Sandbox token issuance unavailable: SBX not ready")
            return nil
        }
        guard let cstr = sbx_issue_token(extClass, path) else {
            logmsg("sbx_issue_token returned nil")
            return nil
        }
        defer { sbx_freestr(cstr) }
        return String(cString: cstr)
    }

    @Published public var sceneTransitioning = false
    @Published public var dsfailed = false
    @Published public var dsattempted = false
    @Published public var showLogs = false
    public var fontpath = ""
    public var monofontpath = ""
    public var italicfontpath = ""
    public var ytProc: SBProcStub? = nil
    // Pocket Poster is unavailable in this UI compatibility layer.
    public func PPHelper() -> Bool { false }
}



extension UIDevice {
    static func _hasHomeButton() -> Bool { false }
}


public class VarCleanBridge {
    public static func loadRulesNamed(_ name: String, in bundle: Bundle, error: UnsafeMutablePointer<NSError?>?) -> [String: Any]? {
        return nil
    }
    public static func probePathExists(_ path: String, isDirectory: UnsafeMutablePointer<ObjCBool>, isSymlink: UnsafeMutablePointer<ObjCBool>) -> Bool {
        return false
    }
}


public enum logsdisplaymode: String {
    case toolbar, sheet
}
public final class Haptic: Sendable {
    public static let shared = Haptic()
    public enum Style: Sendable { case favorites, presets }
    public func feedback(_ style: Style) {
        DispatchQueue.main.async {
            let config = UserDefaults.standard.data(forKey: "studio.settings")
                .flatMap { try? Preferences.decode($0) } ?? Preferences()
            guard config.feedback, (style == .favorites ? config.favoriteFeedback : config.presetFeedback) else { return }
            let intensity: UIImpactFeedbackGenerator.FeedbackStyle =
                config.strength == "heavy" ? .heavy : config.strength == "medium" ? .medium : .light
            UIImpactFeedbackGenerator(style: intensity).impactOccurred()
        }
    }
}


// Keep the UI's version filters active in all configurations.
let weonadebugbuild_pjbweouttahereexclamationmark = false

struct HeaderDropdown: View {
    let text: String
    let icon: String
    @Binding var isExpanded: Bool
    let useItemCount: Bool
    let itemCount: Int

    var body: some View {
        Button {
            withAnimation { isExpanded.toggle() }
        } label: {
            HStack {
                Label(text, systemImage: icon)
                Spacer()
                if useItemCount { Text(String(itemCount)).monospacedDigit() }
                Image(systemName: isExpanded ? "chevron.down" : "chevron.forward")
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(isExpanded ? Text("Expanded") : Text("Collapsed"))
    }
}

struct PlainToggle: View {
    enum InfoType { case warning }

    let text: String
    let icon: String
    var minSupportedVersion: Double = 0
    var infoType: InfoType? = nil
    var infoMessage: String? = nil
    @Binding var isOn: Bool

    private var supported: Bool {
        let major = Int(minSupportedVersion)
        let minor = Int(((minSupportedVersion - Double(major)) * 10).rounded())
        return ProcessInfo.processInfo.isOperatingSystemAtLeast(
            OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $isOn) { Label(text, systemImage: icon) }
                .disabled(!supported)
            if let infoMessage {
                Label(infoMessage, systemImage: infoType == .warning ? "exclamationmark.triangle" : "info.circle")
                    .font(.footnote)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}


public func screentime_disable(_ agent: Bool, _ usage: Bool, _ homed: Bool, _ family: Bool) -> Bool {
    return false
}
public func screentime_enable() -> Bool {
    return false
}

public func ota_set_disabled(_ disabled: Bool) -> Bool { false }


public func cy_set_var_rw(_ flag: Int32) {}
public func unzip_logmsg(_ msg: String) {}
public func crashproc(_ name: UnsafePointer<CChar>) -> Int32 { 0 }
public func isdebugged() -> Bool { false }
public func findcachedataoff(_ key: String) -> Int { 0 }
public let mgCurrentPath = "/private/var/containers/Shared/SystemGroup/systemgroup.com.apple.mobilegestaltcache/Library/Caches/com.apple.MobileGestalt.plist"
public func verifyPlist(_ plist: Any, targetPath: String) throws -> Data { Data() }


public class GlobalLogger {
    public static let shared = GlobalLogger()
    public func log(_ msg: String) {}
}
public let globallogger = GlobalLogger.shared

public func enable_jit(_ proc: Any?, _ bundleID: UnsafePointer<CChar>) -> Int32 { -1 }
