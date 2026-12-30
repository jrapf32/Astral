import SwiftUI

struct LaraLoaderCapabilities: View {
    @ObservedObject var session: LoaderSession
    @ObservedObject private var mgr = laramgr.shared
    let copyIcons: (IconTheme) async throws -> String
    @State private var copying = false
    @State private var receipt: String?
    @State private var failure: String?
    @State private var cylinderSelection: Set<String>
    @State private var cylinderSetting: String
    @State private var cylinderApplying = false
    @State private var cylinderApplyGeneration = 0
    @State private var milkywayFailure: String?

    private static let cylinderEffects: [String] = {
        let list: [String] = (cyl_all_effects() as? [String]) ?? []
        return list.isEmpty ? ["Cube"] : list
    }()

    init(session: LoaderSession, copyIcons: @escaping (IconTheme) async throws -> String) {
        self.session = session
        self.copyIcons = copyIcons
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

    private var selectionName: String {
        var name = cyCStringBuffer()
        cy_sbl_selected_name(&name, name.count)
        let selected = cyString(from: name)
        return selected.isEmpty ? "None" : selected
    }

    var body: some View {
        let host = session.host as? LaraTweakHost
        let linked = session.configuration.deviceThemeID != nil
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
                        } catch {
                            milkywayFailure = error.localizedDescription
                        }
                    }
                } label: {
                    Label("Close All Windows", systemImage: "xmark.rectangle")
                }
                if let milkywayFailure {
                    Text(milkywayFailure)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("MilkyWay Reborn")
            } footer: {
                Text("Long-press an app card in the App Switcher, or use Open App in Window above.")
            }
        }

        Section {
            NavigationLink {
                CylinderEffectPicker(effects: Self.cylinderEffects, selection: $cylinderSelection) { selection in
                    updateCylinderEffect(selection)
                }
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
            if let receipt {
                Label(receipt, systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
            } else if copying {
                ProgressView("Copying icons…")
            } else if !linked && !session.applying {
                Button {
                    copying = true
                    failure = nil
                    Task {
                        defer { copying = false }
                        do { receipt = try await copyIcons(theme) }
                        catch { failure = error.localizedDescription }
                    }
                } label: {
                    Label("Copy and select theme", systemImage: "square.on.square")
                        .frame(minHeight: 44, alignment: .leading)
                }
            }
            LabeledContent("Selected theme", value: selectionName)
            if let host {
                if host.status[.theme] == .editedElsewhere {
                    Text("Manual SnowBoard Lite change kept.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Button {
                    failure = nil
                    Task {
                        do {
                            let selection = host.selectedTheme
                            guard linked || selection != nil else { throw LoaderError("Select a theme first.") }
                            try await session.update { $0.deviceThemeID = linked ? nil : selection }
                        } catch { failure = error.localizedDescription }
                    }
                } label: {
                    if session.applying {
                        ProgressView("Updating icons…")
                    } else {
                        Label(linked ? "Stop managing theme" : "Apply selected theme",
                              systemImage: linked ? "stop.circle" : "checkmark.circle")
                            .frame(minHeight: 44, alignment: .leading)
                    }
                }
                .disabled(copying || session.applying || !ready || (!linked && host.selectedTheme == nil))
            }
            if let failure {
                Text(failure)
                    .font(.subheadline)
                    .foregroundStyle(.red)
            }
        } header: {
            Text("SnowBoard Lite")
        } footer: {
            Text("Copy selects a local theme. Stop restores stock icons while the loader manages the selection.")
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
            case .theme: value = "Applied"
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
    let onChange: (Set<String>) -> Void

    var body: some View {
        List {
            Section {
                Text("Choose one effect, or combine several. The effect plays while you swipe between Home Screen pages.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Section("Effects") {
                ForEach(effects, id: \.self) { effect in
                    Button {
                        var next = selection
                        if next.contains(effect) {
                            if next.count > 1 { next.remove(effect) }
                        } else {
                            next.insert(effect)
                        }
                        selection = next
                        onChange(next)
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
                }
            }
        }
        .astralSurface()
        .navigationTitle("Cylinder Effect")
        .navigationBarTitleDisplayMode(.inline)
    }
}
