import Foundation

@main
struct HapticPreferencesTests {
    static func main() {
        let suite = "HapticTests." + UUID().uuidString
        guard let defaults = UserDefaults(suiteName: suite) else { fatalError("Missing test suite") }
        defer { defaults.removePersistentDomain(forName: suite) }
        typealias Preference = HapticPreference
        precondition(Preference.strength(defaults: defaults) == .light)
        for strength in Preference.Strength.allCases {
            defaults.set(strength.rawValue, forKey: Preference.strengthKey)
            precondition(Preference.strength(defaults: defaults) == strength)
        }
        defaults.set("unknown", forKey: Preference.strengthKey)
        precondition(Preference.strength(defaults: defaults) == .light)
        for action in Preference.Action.allCases {
            precondition(Preference.allowed(action, defaults: defaults))
            defaults.set(false, forKey: action.key)
            for other in Preference.Action.allCases {
                precondition(Preference.allowed(other, defaults: defaults) == (other != action))
            }
            precondition(Preference.allowed(defaults: defaults))
            defaults.set(false, forKey: Preference.enabledKey)
            precondition(!Preference.allowed(defaults: defaults))
            for other in Preference.Action.allCases {
                precondition(!Preference.allowed(other, defaults: defaults))
            }
            defaults.set(true, forKey: Preference.enabledKey)
            precondition(!Preference.allowed(action, defaults: defaults))
            defaults.removeObject(forKey: action.key)
        }
        print("Haptic preferences passed")
    }
}
