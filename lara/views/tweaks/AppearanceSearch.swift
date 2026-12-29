import Foundation

enum AppearancePage: String, CaseIterable, Identifiable {
    case darkBoard = "DarkBoard"
    case preview = "Appearance previews"
    case loader = "Tweak Loader"
    case glass = "Liquid Glass"
    case springboard = "SpringBoard Customizer"
    case passcode = "Passcode Theme"
    case remote = "RemoteCall Customizer"
    case icons = "Show Hidden Icons"
    case fonts = "Font Overwrite"
    case colors = "SystemColor Patcher"

    var id: String { rawValue }

    struct Match: Identifiable {
        let page: AppearancePage
        let detail: String
        let rank: Int
        var id: String { page.id }
    }

    // Keep each setting and its aliases together so unrelated rows can't
    // accidentally satisfy different words of a multi-word search.
    private func settings(version: Double) -> [(String, String)] {
        switch self {
        case .darkBoard:
            return [("Icon theme gallery", "dark board previews explore authors cowabunga")]
        case .preview:
            return [
                ("Rows and columns", "home screen homescreen layout icon grid springboard"),
                ("Show dock", "home screen layout"),
                ("Glass background", "material transparency"),
                ("Tint", "colour color hue"),
                ("Saved previews", "layout presets profiles save reset")
            ]
        case .loader:
            return [("Library", "astral astralloader laraloader home screen themes search filters"),
                    ("Unsaved changes only", "drafts filter library"),
                    ("SnowBoard", "themes icons")]
        case .glass:
            return [
                ("Show live preview", "comparison"),
                ("Compare with saved preview", "flat gray grey background comparison reset"),
                ("Enable Solarium Fallback", "gray grey background"),
                ("Disable Liquid Glass", "turn off flat interface"),
                ("Disable Specular Motion", "reflection"),
                ("Disable Outer Refraction", "edges"),
                ("Disable Solarium HDR", "high dynamic range"),
                ("Disable Liquid Glass on LS Clock", "lock screen lockscreen time"),
                ("Disable Liquid Glass on Dock", "home screen")
            ]
        case .springboard:
            var choices = [("Layout preview and presets", "home screen grid customization")]
            if version <= 27.2 {
                choices += [("Home Bar", "homebar hide gesture indicator"),
                            ("App Switcher Blur", "multitasking background")]
            }
            if version <= 18.9 {
                choices += [("Dock", "home screen background color hide"),
                            ("Folder Background", "colour color"),
                            ("Folder Blur", "background"),
                            ("CC Module Background", "control center colour color"),
                            ("CC Background Blur", "control center"),
                            ("Library Pod Background", "app library"),
                            ("Notification Banner Background", "alerts color"),
                            ("Notification Banner Shadow", "alerts")]
            }
            return choices
        case .passcode:
            return [("Import Theme", "lock screen lockscreen keypad images photos zip passthm"),
                    ("Explore", "lock screen gallery"),
                    ("Clear All Keys", "keypad reset preview"),
                    ("Restore Original Icons", "keypad reset lock screen")]
        case .remote:
            return [("Date format", "status bar clock time format"),
                    ("Performance HUD", "display overlay")]
        case .icons:
            return [("Home Screen", "homescreen app icons visibility")]
        case .fonts:
            return [("Target Style", "typography typeface text"),
                    ("Font Repos", "repositories library")]
        case .colors:
            return [("System colors", "colours interface palette")]
        }
    }

    private static func normalize(_ string: String) -> String {
        string.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                       locale: Locale(identifier: "en_US_POSIX"))
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // nil means no query. An empty array means a real query had no matches.
    static func results(_ input: String, version: @autoclosure () -> Double) -> [Match]? {
        guard !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let query = normalize(input)
        guard !query.isEmpty else { return [] }
        let terms = query.split(separator: " ").map(String.init)
        let systemVersion = version()
        var found: [Match] = []
        for page in allCases {
            let title = normalize(page.rawValue)
            let compact = title.replacingOccurrences(of: " ", with: "")
            if terms.allSatisfy({ title.contains($0) || compact.contains($0) }) {
                found.append(Match(page: page, detail: "", rank: title == query ? 0 : 1))
                continue
            }
            var best: Match?
            for (label, aliases) in page.settings(version: systemVersion) {
                let setting = normalize(label)
                let words = [title, compact, setting, setting.replacingOccurrences(of: " ", with: ""), normalize(aliases)].joined(separator: " ")
                guard terms.allSatisfy({ words.contains($0) }) else { continue }
                let score = setting == query ? 0 : (setting.contains(query) ? 2 : 3)
                if score < (best?.rank ?? Int.max) {
                    best = Match(page: page, detail: label, rank: score)
                }
            }
            if let best { found.append(best) }
        }
        return found.sorted {
            $0.rank == $1.rank ? $0.page.rawValue < $1.page.rawValue : $0.rank < $1.rank
        }
    }
}

// Preserve the order of selection and ignore entries from removed pages.
struct AppearanceFavorites {
    private(set) var pages: [AppearancePage] = []

    init(_ stored: String) {
        for id in stored.split(separator: "|") {
            if let page = AppearancePage(rawValue: String(id)), !pages.contains(page) {
                pages.append(page)
            }
        }
    }

    var stored: String { pages.map(\.rawValue).joined(separator: "|") }

    mutating func toggle(_ page: AppearancePage) {
        if pages.contains(page) {
            pages.removeAll { $0 == page }
        } else {
            pages.append(page)
        }
    }
}
