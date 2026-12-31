import Foundation

@main
struct GravitySettingsTests {
    static func main() throws {
        let catalog = URL(fileURLWithPath: "astral/classes/tweaks/TweakLoader/TweakCore/Catalog.json")
        let recipes = try Recipe.catalog(Data(contentsOf: catalog))
        let id = "lara.gravity"
        let legacy = Data("""
        [{"id":"lara.gravity","enabled":true,"values":{"dockPhysics":"false","tilt":"-6"}}]
        """.utf8)
        var library = try Library(bundled: recipes, saved: legacy)
        precondition(library.output[.controlCenterPhysics] == "false")
        try library.set(id, .controlCenterPhysics, "true")
        library = try Library(bundled: recipes, saved: library.saved())
        precondition(library.output[.controlCenterPhysics] == "true")
        precondition(library.output[.dockPhysics] == "false")
        precondition(library.output[.tilt] == "-6")

        library.enable(id, false)
        precondition(library.output[.controlCenterPhysics] == nil)
        library.enable(id, true)
        precondition(library.output[.controlCenterPhysics] == "true")
        library.reset(id)
        library = try Library(bundled: recipes, saved: library.saved())
        precondition(library.output[.controlCenterPhysics] == "false")
        precondition(library.output[.dockPhysics] == "true")
        print("Gravity settings tests passed")
    }
}
