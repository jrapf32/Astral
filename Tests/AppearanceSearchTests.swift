import Foundation

@main
struct SearchTests {
    static func main() {
        func search(_ text: String, _ version: Double = 27.2) -> [AppearancePage.Match] {
            AppearancePage.results(text, version: version) ?? []
        }
        precondition(AppearancePage.results("  \n ", version: 27.2) == nil)
        precondition(search("?!").isEmpty && search("unrelated-zzz").isEmpty)
        precondition(search("  HOME   bAr  ").first?.page == .springboard)
        precondition(search("home-bar").first?.detail == "Home Bar")
        precondition(search("homebar").first?.page == .springboard)
        precondition(search("home bar", 27.3).isEmpty)
        precondition(search("folder blur", 18.0).first?.page == .springboard)
        precondition(search("folder blur").isEmpty)
        precondition(search("líquidglass").first?.page == .glass)
        precondition(search("lock screen clock").first?.page == .glass)
        precondition(search("clock format").first?.page == .remote)
        precondition(search("draft").first?.page == .loader)
        precondition(search("layout preset").contains { $0.page == .preview })
        precondition(search("keypad pho").first?.page == .passcode)
        precondition(search("system colors").first?.page == .colors)
        precondition(search("typeface").first?.page == .fonts)
        precondition(search("hidden icons").first?.page == .icons)
        precondition(search("dark board").first?.page == .darkBoard)
        precondition(search("icon theme gallery").first?.page == .darkBoard)
        for page in AppearancePage.allCases {
            let matches = search(page.rawValue)
            precondition(matches.first?.page == page, "Title mismatch: \(page.rawValue)")
            precondition(Set(matches.map(\.id)).count == matches.count)
        }
        var favorites = AppearanceFavorites("unknown||Liquid Glass|Liquid Glass|old")
        precondition(favorites.pages == [.glass])
        favorites.toggle(.fonts)
        favorites.toggle(.preview)
        favorites.toggle(.glass)
        precondition(AppearanceFavorites(favorites.stored).pages == [.fonts, .preview])
        favorites.toggle(.fonts)
        favorites.toggle(.preview)
        precondition(favorites.stored.isEmpty)
        for page in AppearancePage.allCases { favorites.toggle(page) }
        precondition(AppearanceFavorites(favorites.stored).pages == AppearancePage.allCases)
        print("Appearance search and favorites checks passed")
    }
}
