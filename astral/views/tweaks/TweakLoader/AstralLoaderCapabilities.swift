import SwiftUI

struct LaraLoaderCapabilities: View {
    @ObservedObject var session: LoaderSession
    @ObservedObject private var mgr = laramgr.shared
    @State private var failure: String?
    @State private var cylinderSelection: Set<String>
    @State private var cylinderSetting: String
    @State private var cylinderApplying = false
    @State private var cylinderApplyGeneration = 0
    @State private var milkywayFailure: String?
    @State private var windowsHidden = false

    private static let cylinderEffects: [String] = {
        let list: [String] = (cyl_all_effects() as? [String]) ?? []
        return list.isEmpty ? ["Cube"] : list
    }()

    private let showEffectsOnly: Bool

    init(session: LoaderSession, showEffectsOnly: Bool = false) {
        self.showEffectsOnly = showEffectsOnly
        self.session = session
        let all = Self.cylinderEffects
        let raw = UserDefaults.standard.string(forKey: "CylinderEffect") ?? "Cube"
        let picked = raw.components(separatedBy: "\n").filter { all.contains($0) }
        let initial = picked.isEmpty ? (all.contains("Cube") ? ["Cube"] : Array(all.prefix(1))) : picked
        _cylinderSelection = State(initialValue: Set(initial))
        _cylinderSetting = State(initialValue: initial.joined(separator: "\n"))
    }

    private func updateCylinderEffect(_ selection: Set<String>) {
        let ordered = Self.cylinderEffects.filter { selection.contains($0) }
        let setting = ordered.isEmpty ? "Cube" : ordered.joined(separator: "\n")
        cylinderSetting = setting
        UserDefaults.standard.set(setting, forKey: "CylinderEffect")
        UserDefaults.standard.synchronize()
        scheduleCylinderReapply()
    }

    private func scheduleCylinderReapply() {
        guard let host = session.host as? LaraTweakHost,
              host.plugins.cylinder != nil else { return }
        cylinderApplyGeneration += 1
        if cylinderApplying { return }
        cylinderApplying = true
        Task { @MainActor in
            var appliedGeneration = 0
            while appliedGeneration != cylinderApplyGeneration {
                while session.applying {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                let target = cylinderApplyGeneration
                guard let currentHost = session.host as? LaraTweakHost,
                      currentHost.plugins.cylinder != nil else { break }
                do {
                    try await session.reapply()
                    failure = nil
                } catch {
                    failure = error.localizedDescription
                }
                appliedGeneration = target
            }
            cylinderApplying = false
        }
    }

    var body: some View {
        if showEffectsOnly {
            effectPicker
        } else {
            hostSections
        }
    }

    private var effectPicker: some View {
        CylinderEffectPicker(effects: Self.cylinderEffects, selection: $cylinderSelection,
                             failure: failure, onChange: updateCylinderEffect)
    }

    @ViewBuilder private var hostSections: some View {
        let host = session.host as? LaraTweakHost
        let iconsEnabled = session.configuration.iconsEnabled
        let broken = mgr.sbProc?.isBroken ?? false
        let ready = mgr.rcready && mgr.sbProc != nil && !broken
        Section {
            HStack(spacing: 10) {
                Circle()
                    .fill(ready ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(broken ? "SpringBoard session faulted" : ready ? "SpringBoard connected" : "SpringBoard unavailable")
                    .font(.body.weight(.semibold))
            }
            if mgr.sceneTransitioning || mgr.rcrunning {
                ProgressView("Reconnecting…")
            } else if broken {
                Text("Open Astral’s first tab (wrench icon), tap Respring, then Initialize RemoteCall before applying again.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else if !ready {
                Text("Initialize SpringBoard RemoteCall on Astral’s first tab (wrench icon), then apply or reapply your configuration.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if host?.needsRecovery == true {
                Label("Rollback incomplete. Check the device and Astral’s log.", systemImage: "exclamationmark.triangle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.red)
            }
        }

        Section("Home Layout") {
            setting(.scale, "Home icon scale", range: "50–150%")
            setting(.radius, "Home icon corner radius", range: "0–30")
            setting(.columns, "Home columns", range: "3–6")
            setting(.hideLabels, "Home labels")
        }

        LaraCustomTweaksSection()

        Section {
            effect("Gravity Lite", enabled: host?.gravity != nil)
            effect("MilkyWay Reborn", enabled: host?.plugins.milkyway != nil)
            effect("Snow", enabled: host?.plugins.snow != nil)
            effect("IconBounce", enabled: host?.plugins.lift != nil)
            effect("Cylinder", enabled: host?.plugins.cylinder != nil)
        } header: {
            Text("Device Effects")
        } footer: {
            Text("IconBounce runs continuously on Home. Gravity maps drop and tilt to force and angle. Enable tweaks in the Tweak Loader list; enabled tweaks reapply when RemoteCall initializes.")
        }

        if host?.plugins.milkyway != nil {
            Section {
                LaraMilkyWayAccessory()
                Button {
                    milkywayFailure = nil
                    Task { @MainActor in
                        do {
                            try await LaraMilkyWayController.closeAll(manager: mgr)
                            windowsHidden = false
                        } catch {
                            milkywayFailure = error.localizedDescription
                        }
                    }
                } label: {
                    Label("Close All Windows", systemImage: "xmark.rectangle")
                }
                Button {
                    milkywayFailure = nil
                    let next = !windowsHidden
                    Task { @MainActor in
                        do {
                            try await LaraMilkyWayController.setWindowsHidden(next, manager: mgr)
                            windowsHidden = next
                        } catch {
                            milkywayFailure = error.localizedDescription
                        }
                    }
                } label: {
                    Label(windowsHidden ? "Show All Windows" : "Hide All Windows",
                          systemImage: windowsHidden ? "eye" : "eye.slash")
                }
                if let milkywayFailure {
                    Text(milkywayFailure)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("MilkyWay Reborn")
            } footer: {
                Text("Zetsu-style split panes, landscape rotation, and show/hide controls. Hold and drag an app card onto another app in the App Switcher to split them based on device orientation, or use Open App in Window above.")
            }
        }

        Section {
            NavigationLink {
                effectPicker
            } label: {
                LabeledContent("Effect", value: cylinder_effect_summary(cylinderSetting))
            }
            Text("Plays while you swipe between Home Screen pages.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if let failure {
                Text(failure)
                    .font(.subheadline)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Cylinder")
        } footer: {
            Text("Cylinder page effects integrated from vishalvinjapuri/ios-cylinder, based on Cylinder by Reed Weichler and Ryan Nair's Cylinder-Reborn.")
        }

        Section {
            let theme = session.configuration.icons
            LabeledContent(theme.name, value: "\(theme.images.count) icons")
            LabeledContent("Theme source", value: session.configuration.customTheme ? "Imported" : "Bundled")
            if let host {
                LabeledContent("Application", value: iconsEnabled ? "On" : "Off")
                    .foregroundStyle(iconsEnabled ? .green : .secondary)
                Button {
                    failure = nil
                    Task {
                        do {
                            try await session.update { $0.iconsEnabled.toggle() }
                        } catch { failure = error.localizedDescription }
                    }
                } label: {
                    if session.applying {
                        ProgressView("Updating icons…")
                    } else {
                        Label(iconsEnabled ? "Restore Stock Icons" : "Apply Custom Icons",
                              systemImage: iconsEnabled ? "stop.circle" : "checkmark.circle")
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
                .disabled(session.applying || !ready || (!iconsEnabled && theme.images.isEmpty))
                if host.needsRecovery {
                    Text("Icon rollback was incomplete. Reapply after restoring SpringBoard.")
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
            }
            if let failure {
                Text(failure)
                    .font(.subheadline)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("Custom Icons")
        } footer: {
            Text("Applies the selected theme’s PNGs directly to SpringBoard through the Tweak SDK. Import or restore icons in Theme on the Tweak Loader screen.")
        }

        Section("Preview Only") {
            Text("Tap-triggered bounce, swipe transitions, corners, icon tint, grayscale, compact spacing, and wallpaper.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private func effect(_ name: String, enabled: Bool) -> some View {
        let host = session.host as? LaraTweakHost
        let unknown = host?.needsRecovery == true || (enabled && host?.confirmed != true)
        return LabeledContent(name) {
            Text(unknown ? "Unconfirmed" : enabled ? "On" : "Off")
                .font(.subheadline.weight(enabled || unknown ? .semibold : .regular))
                .foregroundStyle(unknown ? Color.orange : enabled ? Color.green : Color.secondary)
        }
    }

    private func setting(_ key: LaraTweakHost.Preference, _ title: String, range: String = "") -> some View {
        let host = session.host as? LaraTweakHost
        let value: String
        let active: Bool
        switch host?.status[key] ?? .inactive {
        case .saved(let number) where host?.confirmed == true:
            active = true
            switch key {
            case .scale: value = "\(number.intValue)% applied"
            case .radius: value = String(format: "%.1f pt applied", number.doubleValue)
            case .columns: value = "\(number.intValue) applied"
            case .hideLabels: value = number.boolValue ? "Hidden" : "Default"
            }
        case .saved: value = "Unconfirmed"; active = true
        case .inactive: value = "Unchanged"; active = false
        case .outsideRange: value = "Preview only (\(range))"; active = false
        case .editedElsewhere: value = "Manual edit kept"; active = false
        }
        return LabeledContent(title) {
            Text(value)
                .font(.subheadline.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? .primary : .secondary)
        }
    }
}


private struct CylinderEffectPicker: View {
    let effects: [String]
    @Binding var selection: Set<String>
    let failure: String?
    let onChange: (Set<String>) -> Void
    @State private var query = ""
    @State private var combining = false

    private var filtered: [String] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty ? effects : effects.filter {
            cyl_effect_title($0).localizedCaseInsensitiveContains(term) ||
            cyl_effect_author($0).localizedCaseInsensitiveContains(term)
        }
    }

    private func choose(_ next: Set<String>) {
        guard !next.isEmpty, next != selection else { return }
        selection = next
        onChange(next)
    }

    var body: some View {
        List {
            Section {
                Toggle("Combine", isOn: Binding(get: { combining }, set: { enabled in
                    combining = enabled
                    if !enabled, let first = effects.first(where: { selection.contains($0) }) {
                        choose([first])
                    }
                }))
                if combining {
                    Button("Select All (\(effects.count))") { choose(Set(effects)) }
                        .disabled(selection.count == effects.count)
                }
                if effects.contains("Cube") {
                    Button("Reset to Cube") {
                        combining = false
                        choose(["Cube"])
                    }
                }
                if let failure {
                    Text(failure).foregroundStyle(.red)
                }
            } footer: {
                Text(combining
                     ? "\(selection.count) selected. Turning off Combine keeps the first selected effect in list order."
                     : "Tap an effect to replace the current selection. Changes are saved immediately.")
            }
            Section("Effects (\(filtered.count))") {
                if filtered.isEmpty { Text("No matching effects").foregroundStyle(.secondary) }
                ForEach(filtered, id: \.self) { effect in
                    Button {
                        if combining {
                            choose(selection.symmetricDifference([effect]))
                        } else {
                            choose([effect])
                        }
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(cyl_effect_title(effect))
                                Text(cyl_effect_author(effect))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if selection.contains(effect) {
                                Image(systemName: "checkmark")
                                    .font(.body.weight(.semibold))
                                    .foregroundStyle(.tint)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection.contains(effect) ? .isSelected : [])
                }
            }
        }
        .astralSurface()
        .onAppear { combining = selection.count > 1 || combining }
        .searchable(text: $query, prompt: "Effect or author")
        .navigationTitle("Cylinder Effects")
        .navigationBarTitleDisplayMode(.inline)
    }
}
