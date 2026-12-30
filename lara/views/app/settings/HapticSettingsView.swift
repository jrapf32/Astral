import SwiftUI

struct HapticSettingsView: View {
    @AppStorage(HapticPreference.enabledKey) private var enabled = true
    @AppStorage(HapticPreference.strengthKey) private var strength = HapticPreference.Strength.light.rawValue
    @AppStorage(HapticPreference.Action.favorites.key) private var favorites = true
    @AppStorage(HapticPreference.Action.presets.key) private var presets = true
    @AppStorage(HapticPreference.Action.copyLogs.key) private var copyLogs = true

    var body: some View {
        Form {
            Section {
                Toggle("Haptic Feedback", isOn: $enabled)
            } footer: {
                Text("Controls feedback from Astral. Your iOS system settings stay unchanged.")
            }

            Section("Strength") {
                Picker("Strength", selection: $strength) {
                    ForEach(HapticPreference.Strength.allCases, id: \.rawValue) { level in
                        Text(level.rawValue.capitalized).tag(level.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Button {
                    Haptic.shared.feedback()
                } label: {
                    Label("Test Haptic", systemImage: "waveform")
                }
                .disabled(!Haptic.supported)
                if !Haptic.supported {
                    Text("Haptic feedback is unavailable on this device.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .disabled(!enabled)

            Section("Play feedback when") {
                Toggle("Adding or removing favorites", isOn: $favorites)
                Toggle("Saving a preview preset", isOn: $presets)
                Toggle("Copying logs", isOn: $copyLogs)
            }
            .disabled(!enabled)
        }
        .astralSurface()
        .navigationTitle("Haptics")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if HapticPreference.Strength(rawValue: strength) == nil {
                strength = HapticPreference.Strength.light.rawValue
            }
        }
    }
}
