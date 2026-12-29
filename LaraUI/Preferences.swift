import Foundation

enum Screen: String, Codable, CaseIterable, Identifiable {
    case layout = "Home Screen", themes = "Themes", presets = "Saved Presets", appearance = "Appearance"
    case icons = "App Icon", haptics = "Haptics", device = "Device Information"
    case diagnostics = "Diagnostics", log = "Activity Log", backup = "Configuration"
    var id: String { rawValue }
    var symbol: String {
        switch self {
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
        case .layout: return "rows columns grid dock glass preview"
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
