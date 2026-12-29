import SwiftUI

struct LayoutPreview: View {
    let draft: LayoutDraft
    var hideBar = false
    var clearDock = false
    var body: some View {
        VStack(spacing: 6) {
            Grid(horizontalSpacing: 7, verticalSpacing: 5) {
                ForEach(0..<draft.rows, id: \.self) { y in
                    GridRow {
                        ForEach(0..<draft.columns, id: \.self) { x in
                            RoundedRectangle(cornerRadius: 4)
                                .fill(.white.opacity((x + y).isMultiple(of: 3) ? 0.95 : 0.48))
                                .frame(width: 14, height: 14)
                        }
                    }
                }
            }
            Spacer(minLength: 2)
            if draft.dock {
                HStack {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 4).fill(.white).frame(width: 14, height: 14)
                    }
                }
                .padding(7)
                .background(clearDock ? AnyShapeStyle(Color.clear) : draft.glass ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.black.opacity(0.6)), in: Capsule())
            }
            Capsule().fill(.white).frame(width: 45, height: 3).opacity(hideBar ? 0 : 1)
        }
        .padding(12).frame(width: 158, height: 224)
        .background(draft.theme.wash.background(.black))
        .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 23).stroke(.white.opacity(0.24)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(draft.theme.rawValue), \(draft.rows) rows and \(draft.columns) columns")
    }
}

struct ThemeStrip: View {
    @EnvironmentObject private var studio: Studio
    var body: some View {
        Section("Theme previews") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(Palette.allCases, id: \.rawValue) { theme in
                        Button {
                            studio.config.draft.theme = theme
                            studio.feedback()
                        } label: {
                            VStack {
                                LayoutPreview(draft: preview(theme))
                                HStack {
                                    Text(theme.rawValue).font(.subheadline.bold())
                                    if theme == studio.config.draft.theme { Image(systemName: "checkmark.circle.fill") }
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                }.scrollTargetLayout()
            }.scrollTargetBehavior(.viewAligned)
        }
    }
    private func preview(_ palette: Palette) -> LayoutDraft {
        var item = studio.config.draft
        item.theme = palette
        return item
    }
}

struct LayoutEditor: View {
    @EnvironmentObject private var studio: Studio
    @State private var name = ""
    @State private var message = ""
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        Form {
            Section {
                LayoutPreview(draft: studio.config.draft)
                    .frame(maxWidth: .infinity)
                    .animation(reduce ? nil : .snappy, value: studio.config.draft)
            } footer: { Text("Preview only. Your device’s Home Screen stays unchanged.") }
            Section {
                Picker("Palette", selection: $studio.config.draft.theme) {
                    ForEach(Palette.allCases, id: \.rawValue) { Text($0.rawValue).tag($0) }
                }
                Stepper("Rows: \(studio.config.draft.rows)", value: $studio.config.draft.rows, in: 4...8)
                Stepper("Columns: \(studio.config.draft.columns)", value: $studio.config.draft.columns, in: 3...6)
                Toggle("Dock", isOn: $studio.config.draft.dock)
                Toggle("Glass", isOn: $studio.config.draft.glass).disabled(!studio.config.draft.dock)
                Button("Reset preview") { studio.config.draft = LayoutDraft() }
            }
            Section("Save to Library") {
                TextField("Preset name", text: $name)
                Button("Save preset") {
                    let key = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard (1...40).contains(key.utf8.count) else { message = "Enter a shorter, nonempty name."; return }
                    guard studio.config.saved.count < 40 else { message = "Delete a preset to make room."; return }
                    guard !studio.config.saved.keys.contains(where: { $0.localizedCaseInsensitiveCompare(key) == .orderedSame }) else {
                        message = "That name is already used."
                        return
                    }
                    studio.config.saved[key] = studio.config.draft
                    studio.record("Saved a preset")
                    if studio.config.presetFeedback { studio.feedback() }
                    message = "Saved to Library."
                    name = ""
                }
                if !message.isEmpty { Text(message).font(.footnote) }
            }
        }
    }
}

struct PresetRows: View {
    @EnvironmentObject private var studio: Studio
    var body: some View {
        Section("Saved presets") {
            let names = studio.config.saved.keys.sorted()
            if names.isEmpty { StudioLink(screen: .layout) }
            ForEach(names, id: \.self) { name in
                if let draft = studio.config.saved[name] {
                    NavigationLink {
                        VStack(spacing: 22) {
                            LayoutPreview(draft: draft)
                            Button("Load into preview") {
                                studio.config.draft = draft
                                studio.record("Loaded a preset")
                            }.buttonStyle(.borderedProminent)
                            StudioLink(screen: .layout)
                        }.navigationTitle(name)
                    } label: {
                        HStack {
                            Circle().fill(draft.theme.color).frame(width: 16)
                            Text(name)
                            Spacer()
                            Text("\(draft.columns) × \(draft.rows)").foregroundStyle(.secondary)
                        }
                    }
                }
            }.onDelete { offsets in
                for index in offsets where names.indices.contains(index) {
                    studio.config.saved.removeValue(forKey: names[index])
                }
            }
        }
    }
}

struct StyleSettings: View {
    @EnvironmentObject private var studio: Studio
    var body: some View {
        Form {
            Picker("Mode", selection: $studio.config.mode) {
                ForEach(DisplayMode.allCases, id: \.rawValue) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.inline)
            Section("Accent color") {
                ForEach(Palette.allCases, id: \.rawValue) { color in
                    Button { studio.config.accent = color } label: {
                        HStack {
                            Circle().fill(color.color).frame(width: 24)
                            Text(color.rawValue).foregroundStyle(.primary)
                            Spacer()
                            if studio.config.accent == color { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
        }
    }
}

struct FeedbackSettings: View {
    @EnvironmentObject private var studio: Studio
    var body: some View {
        Form {
            Toggle("Haptic feedback", isOn: $studio.config.feedback)
            Section {
                Picker("Strength", selection: $studio.config.strength) {
                    ForEach(["light","medium","heavy"], id: \.self) { Text($0.capitalized).tag($0) }
                }.pickerStyle(.segmented)
                Button("Test haptic") { studio.feedback() }
                Toggle("Favorites", isOn: $studio.config.favoriteFeedback)
                Toggle("Saving presets", isOn: $studio.config.presetFeedback)
                Toggle("Copying logs", isOn: $studio.config.copyFeedback)
            }.disabled(!studio.config.feedback)
        }
    }
}

struct IconSettings: View {
    @EnvironmentObject private var studio: Studio
    @State private var current = UIApplication.shared.alternateIconName ?? "AppIcon"
    @State private var changing = false
    @State private var error = ""
    var body: some View {
        List {
            ForEach(["AppIcon", "Midnight", "Monochrome"], id: \.self) { icon in
                Button {
                    guard !changing, icon != current else { return }
                    changing = true
                    Task { @MainActor in
                        defer { changing = false }
                        do {
                            try await UIApplication.shared.setAlternateIconName(icon == "AppIcon" ? nil : icon)
                            current = icon
                            error = ""
                            studio.record("Changed app icon")
                        } catch {
                            self.error = error.localizedDescription
                            studio.record("App icon change failed", .error)
                        }
                    }
                } label: {
                    HStack {
                        Text(icon == "AppIcon" ? "Original" : icon)
                        Spacer()
                        if icon == current { Image(systemName: "checkmark") }
                    }
                }.disabled(changing || !UIApplication.shared.supportsAlternateIcons)
            }
            if !UIApplication.shared.supportsAlternateIcons { Text("Alternate icons are unavailable here.") }
            if !error.isEmpty { Text(error).foregroundStyle(.secondary) }
        }
    }
}
