import Foundation

enum Screen: String, Codable, CaseIterable, Identifiable {
    case layout = "Home Screen", themes = "Themes", presets = "Saved Presets", appearance = "Appearance"
    case icons = "App Icon", haptics = "Haptics", device = "Device Information"
    case diagnostics = "Diagnostics", log = "Activity Log", backup = "Configuration"
    case run = "Run Exploit"
    case loader = "Manage Tweaks"
    case remote = "RemoteCall Customizer"
    case glass = "Liquid Glass"
    case spring = "SpringBoard Customizer"
    case passcode = "Passcode Theme"
    case card = "Card Overwrite"
    case decrypt = "App Decrypt"
    case limit = "3 App Bypass"
    case unblock = "Unblacklist"
    case jit = "JIT Enabler"
    case zero = "dirtyZero"
    case hidden = "Show Hidden Icons"
    case gestalt = "MobileGestalt"
    case fonts = "Font Overwrite"
    case colors = "SystemColor Patcher"
    case clean = "VarClean"
    case custom = "Custom Overwrite"
    case ota = "OTA Updates"
    case time = "Screen Time"
    case tools = "Extra Tools"
    case darkboard = "DarkBoard"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .run: return "play.circle.fill"
        case .loader: return "slider.horizontal.3"
        case .remote: return "clock"
        case .glass: return "drop.fill"
        case .spring: return "house.fill"
        case .passcode: return "lock.fill"
        case .card: return "creditcard.fill"
        case .decrypt: return "app.badge"
        case .limit: return "square.stack.3d.up.fill"
        case .unblock: return "checkmark.shield"
        case .jit: return "bolt.fill"
        case .zero: return "wand.and.stars"
        case .hidden: return "eye.fill"
        case .gestalt: return "iphone"
        case .fonts: return "textformat"
        case .colors: return "paintpalette.fill"
        case .clean: return "trash"
        case .custom: return "doc.on.doc"
        case .ota: return "arrow.down.circle"
        case .time: return "hourglass"
        case .tools: return "wrench.and.screwdriver.fill"
        case .darkboard: return "square.grid.2x2.fill"
        case .layout: return "square.grid.3x3"
        case .themes: return "swatchpalette"
        case .presets: return "square.stack"
        case .appearance: return "paintpalette"
        case .icons: return "app.dashed"
        case .haptics: return "waveform"
        case .device: return "info.circle"
        case .diagnostics: return "stethoscope"
        case .log: return "list.bullet.rectangle"
        case .backup: return "arrow.up.arrow.down.circle"
        }
    }
    var terms: String {
        switch self {
        case .run: return "simulation kernel read write remotecall"
        case .loader: return "tweak loader library snowboard"
        case .remote: return "springboard status bar date format performance hud"
        case .glass: return "springboard refraction motion solarium"
        case .spring: return "springboard home bar dock folder blur"
        case .passcode: return "lock screen keypad numbers"
        case .card: return "apps wallet"
        case .decrypt: return "apps applications"
        case .limit: return "apps sideloaded apps"
        case .unblock: return "apps apps"
        case .jit: return "apps apps"
        case .zero: return "user interface home bar dock"
        case .hidden: return "user interface home screen"
        case .gestalt: return "user interface device name island"
        case .fonts: return "user interface typography"
        case .colors: return "user interface palette"
        case .clean: return "system cache storage"
        case .custom: return "system files"
        case .ota: return "system software updates"
        case .time: return "system usage limits"
        case .tools: return "tools ftp server process aslr respring sandbox pocket poster crasher"
        case .darkboard: return "tools icon theme gallery"
        case .layout: return "rows columns grid dock glass appearance previews"
        case .themes: return "gallery wallpaper colors swipe"
        case .presets: return "library layouts saved profiles"
        case .appearance: return "accent oled black dark light mode tint"
        case .icons: return "launcher alternate logo"
        case .haptics: return "vibration feedback strength"
        case .device: return "hardware model storage uptime build ios ram"
        case .diagnostics: return "hangs crashes reports"
        case .log: return "errors warnings events history"
        case .backup: return "json import export backup restore"
        }
    }
    static func matching(_ query: String) -> [Screen] {
        let words = query.split(whereSeparator: { $0.isWhitespace })
        return allCases.filter { page in
            let text = page.rawValue + " " + page.terms
            return words.allSatisfy { text.localizedStandardContains(String($0)) }
        }
    }
}

enum DisplayMode: String, Codable, CaseIterable {
    case system = "System", light = "Light", dark = "Dark", oled = "OLED Black"
}

enum Palette: String, Codable, CaseIterable {
    case lagoon = "Lagoon", violet = "Iris", ember = "Ember", rose = "Orchid", blue = "Cobalt"
}

struct LayoutDraft: Codable, Equatable {
    var theme = Palette.lagoon
    var rows = 6
    var columns = 4
    var dock = true
    var glass = true
    var valid: Bool { (4...8).contains(rows) && (3...6).contains(columns) }
}

struct Preferences: Codable, Equatable {
    var version = 1
    var mode = DisplayMode.system
    var accent = Palette.blue
    var pins: [Screen] = [.layout, .themes]
    var draft = LayoutDraft()
    var saved: [String: LayoutDraft] = [:]
    var feedback = true
    var strength = "light"
    var favoriteFeedback = true
    var presetFeedback = true
    var copyFeedback = true

    mutating func toggle(_ screen: Screen) {
        if pins.contains(screen) { pins.removeAll { $0 == screen } }
        else { pins.append(screen) }
    }

    static let limit = 256 * 1024
    static func decode(_ data: Data) throws -> Self {
        guard data.count <= limit else { throw CocoaError(.fileReadTooLarge) }
        let value = try JSONDecoder().decode(Self.self, from: data)
        guard value.version == 1, value.draft.valid, value.saved.count <= 40,
              Set(value.pins).count == value.pins.count,
              ["light","medium","heavy"].contains(value.strength),
              value.saved.allSatisfy({ name, layout in
                  layout.valid && (1...40).contains(name.utf8.count)
                    && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
              }) else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }
}
