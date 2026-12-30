import Foundation

enum HapticPreference {
    enum Strength: String, CaseIterable {
        case light, medium, heavy
    }

    enum Action: String, CaseIterable {
        case favorites, presets, copyLogs, settings

        var key: String { "lara.haptics." + rawValue }
    }

    static let enabledKey = "lara.haptics.enabled"
    static let strengthKey = "lara.haptics.strength"

    static func allowed(_ action: Action? = nil, defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: enabledKey) as? Bool ?? true else { return false }
        guard let action else { return true }
        return defaults.object(forKey: action.key) as? Bool ?? true
    }

    static func strength(defaults: UserDefaults = .standard) -> Strength {
        Strength(rawValue: defaults.string(forKey: strengthKey) ?? "") ?? .light
    }
}

#if canImport(UIKit)
import UIKit
import Combine
import CoreHaptics

@MainActor
public class Haptic: ObservableObject {
    public static let shared = Haptic()
    static let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    func feedback(_ action: HapticPreference.Action? = nil) {
        guard Self.supported, HapticPreference.allowed(action) else { return }
        let style: UIImpactFeedbackGenerator.FeedbackStyle
        switch HapticPreference.strength() {
        case .light: style = .light
        case .medium: style = .medium
        case .heavy: style = .heavy
        }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    public func play(_ feedbackStyle: UIImpactFeedbackGenerator.FeedbackStyle, intensity: CGFloat = 1.0) {
        guard Self.supported, HapticPreference.allowed(), intensity.isFinite, intensity > 0 else { return }
        UIImpactFeedbackGenerator(style: feedbackStyle).impactOccurred(intensity: min(1, intensity))
    }

    public func notify(_ feedbackType: UINotificationFeedbackGenerator.FeedbackType) {
        guard Self.supported, HapticPreference.allowed() else { return }
        UINotificationFeedbackGenerator().notificationOccurred(feedbackType)
    }
}
#endif
