import Foundation

@main
struct StudioChecks {
    static func main() throws {
        var settings = Preferences()
        settings.toggle(.icons)
        settings.toggle(.layout)
        settings.saved["Ocean"] = LayoutDraft()
        let encoder = JSONEncoder()
        let restored = try Preferences.decode(encoder.encode(settings))
        precondition(restored == settings && restored.pins == [.themes, .icons])
        precondition(Screen.matching("oled BLACK") == [.appearance])
        precondition(Screen.matching("   ").count == Screen.allCases.count)
        for page in Screen.allCases { precondition(Screen.matching(page.rawValue).contains(page)) }
        precondition(Screen.matching("apps jit") == [.jit])
        precondition(Screen.matching("ftp server") == [.tools])
        precondition(Screen.matching("run exploit") == [.run])
        var catalog = settings
        catalog.pins = Screen.allCases
        let pinned = try Preferences.decode(encoder.encode(catalog))
        precondition(pinned.pins == Screen.allCases)
        func reject(_ value: Preferences) throws {
            let data = try encoder.encode(value)
            precondition((try? Preferences.decode(data)) == nil)
        }
        var bad = settings
        bad.version = 99
        try reject(bad)
        bad = settings
        bad.draft.rows = -1
        try reject(bad)
        bad = settings
        bad.pins.append(.themes)
        try reject(bad)
        bad = settings
        bad.saved["Ocean"]?.columns = 99
        try reject(bad)
        precondition((try? Preferences.decode(Data(count: Preferences.limit + 1))) == nil)
        print("Studio checks passed")
    }
}
