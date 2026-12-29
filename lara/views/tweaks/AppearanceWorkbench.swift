import SwiftUI

// App-only mockups. These settings never write to SpringBoard preferences.
private struct AppearanceDraft: Codable, Equatable {
    var columns = 4
    var rows = 6
    var dock = true
    var glass = true
    var tint = 0.59

    var valid: Bool {
        (3...6).contains(columns) && (4...8).contains(rows) && (0...1).contains(tint)
    }
}

struct AppearanceWorkbench: View {
    @AppStorage("lara.appearance.preview.v1") private var saved = Data()
    @State private var draft = AppearanceDraft()
    @State private var presets: [String: AppearanceDraft] = [:]
    @State private var name = ""
    @State private var message = ""
    @State private var loaded = false

    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                mockup
                Stepper("Columns: \(draft.columns)", value: $draft.columns, in: 3...6)
                Stepper("Rows: \(draft.rows)", value: $draft.rows, in: 4...8)
                Toggle("Show dock", isOn: $draft.dock)
                Toggle("Glass background", isOn: $draft.glass)
                Slider(value: $draft.tint, in: 0...1) { Text("Tint") }
                Button("Reset preview") {
                    draft = AppearanceDraft()
                    name = ""
                    message = ""
                }
            } footer: {
                Text("This is a layout mockup. Changes stay in Astral and do not change your Home Screen.")
            }
            Section("Saved previews") {
                TextField("Preset name", text: $name)
                Button("Save as new preset") { save() }
                    .disabled(title.isEmpty || !draft.valid)
                if !message.isEmpty { Text(message).font(.footnote) }
                ForEach(presets.keys.sorted(), id: \.self) { key in
                    Button(key) {
                        if let choice = presets[key], choice.valid {
                            draft = choice
                            name = key
                            message = ""
                        }
                    }
                }
                .onDelete { offsets in
                    let keys = presets.keys.sorted()
                    for index in offsets where keys.indices.contains(index) {
                        presets.removeValue(forKey: keys[index])
                    }
                    message = ""
                    persist()
                }
            }
        }
        .navigationTitle("Appearance preview")
        .onAppear {
            guard !loaded else { return }
            loaded = true
            guard !saved.isEmpty else { return }
            guard let state = try? JSONDecoder().decode(Storage.self, from: saved),
                  state.preview.valid else {
                message = "Could not read the saved preview. Defaults restored."
                return
            }
            draft = state.preview
            presets = state.presets.filter { !$0.key.isEmpty && $0.key.count <= 32 && $0.value.valid }
        }
        .onChange(of: draft) { _ in _ = persist() }
    }

    private struct Storage: Codable {
        let preview: AppearanceDraft
        let presets: [String: AppearanceDraft]
    }

    private func save() {
        guard (1...32).contains(title.count), draft.valid else {
            message = "Use a preset name of 1–32 characters."
            return
        }
        guard presets.count < 24 else {
            message = "Swipe to delete a preset before adding another."
            return
        }
        guard !presets.keys.contains(where: { $0.lowercased() == title.lowercased() }) else {
            message = "Choose a different name to keep both presets."
            return
        }
        presets[title] = draft
        name = ""
        if persist() {
            message = "Preview saved."
            Haptic.shared.feedback(.presets)
        }
    }

    @discardableResult
    private func persist() -> Bool {
        guard loaded, draft.valid else { return false }
        do {
            saved = try JSONEncoder().encode(Storage(preview: draft, presets: presets))
            return true
        } catch {
            message = "Could not save the preview."
            return false
        }
    }

    private var mockup: some View {
        let tint = Color(hue: draft.tint, saturation: 0.7, brightness: 0.85)
        return VStack(spacing: 12) {
            Grid(horizontalSpacing: 10, verticalSpacing: 7) {
                ForEach(0..<draft.rows, id: \.self) { row in
                    GridRow {
                        ForEach(0..<draft.columns, id: \.self) { column in
                            RoundedRectangle(cornerRadius: 5)
                                .fill(.white.opacity((row + column).isMultiple(of: 3) ? 0.88 : 0.52))
                                .frame(width: 19, height: 19)
                        }
                    }
                }
            }
            if draft.dock {
                HStack(spacing: 12) {
                    ForEach(0..<4, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 5).fill(tint).frame(width: 19, height: 19)
                    }
                }
                .padding(9)
                .background(draft.glass ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.white), in: Capsule())
            }
            Capsule().fill(.white).frame(width: 62, height: 3)
        }
        .padding(14)
        .background(LinearGradient(colors: [tint, .black], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 22))
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of \(draft.columns) columns and \(draft.rows) rows")
    }
}
