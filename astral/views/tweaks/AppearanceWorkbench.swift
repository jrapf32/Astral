import SwiftUI

private struct AstralLayoutStore: Codable {
    let preview: AppearanceDraft
    var presets: [String: AppearanceDraft]
}

struct AppearanceWorkbench: View {
    private let initialPreset: String?

    init(preset: String? = nil) {
        initialPreset = preset
    }

    @EnvironmentObject private var mgr: laramgr
    @AppStorage("lara.appearance.preview.v1") private var saved = Data()
    @State private var draft = AppearanceDraft()
    @State private var presets: [String: AppearanceDraft] = [:]
    @State private var name = ""
    @State private var message = ""
    @State private var loaded = false
    @State private var applying = false
    @State private var report: AstralLayoutReport?

    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canApplyGrid: Bool { mgr.rcready && mgr.sbProc != nil && mgr.sbProc?.isBroken == false }
    private var canApplyDock: Bool { mgr.vfsready || mgr.sbxready }
    private var canApply: Bool { canApplyGrid || canApplyDock }

    var body: some View {
        Form {
            Section {
                mockup
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4))
            }
            Section {
                Stepper("Columns: \(draft.columns)", value: $draft.columns, in: 3...6)
                Stepper("Rows: \(draft.rows)", value: $draft.rows, in: 4...8)
                Toggle("Dock background", isOn: $draft.dock)
                Toggle("Glass dock background", isOn: $draft.glass)
                    .disabled(!draft.dock)
                HStack {
                    Image(systemName: "paintpalette.fill").foregroundStyle(Color(hue: draft.tint, saturation: 0.75, brightness: 0.9))
                    Slider(value: $draft.tint, in: 0...1) { Text("Dock tint") }
                        .tint(Color(hue: draft.tint, saturation: 0.75, brightness: 0.9))
                        .disabled(!draft.dock)
                }
                Button("Reset preview") {
                    draft = AppearanceDraft()
                    name = ""
                    message = ""
                }
            } header: {
                Label("Layout", systemImage: "square.grid.3x3")
            } footer: {
                Text("Grid, dock background, glass and tint. Tap Apply to Device to write these settings through Astral's exploit session.")
            }
            Section {
                Button {
                    Task { await applyToDevice() }
                } label: {
                    HStack {
                        if applying {
                            ProgressView()
                        }
                        Text(applying ? "Applying…" : "Apply to Device")
                    }
                }
                .disabled(applying || !canApply)

                if !mgr.dsready {
                    Text("Run Exploit on Home first.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    capability("Home Screen grid", ready: canApplyGrid,
                               missing: "initialize SpringBoard RemoteCall on Home")
                    capability("Dock background, tint and glass", ready: canApplyDock,
                               missing: "initialize VFS or the sandbox escape")
                }

                if let report {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(report.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(report.errors.isEmpty ? Color.green : Color.orange)
                        Text(report.message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                }
            } header: {
                Label("Device", systemImage: "ant")
            } footer: {
                Text("Uses the active exploit session. Dock and Liquid Glass changes require a respring.")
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
        .astralSurface()
        .navigationTitle("Astral Studio")
        .astralRecent(.preview)
        .onAppear {
            let firstVisit = !loaded
            loaded = true
            guard !saved.isEmpty else { return }
            guard let state = try? JSONDecoder().decode(AstralLayoutStore.self, from: saved),
                  state.preview.valid else {
                message = "Could not read the saved preview. Defaults restored."
                return
            }
            if firstVisit { draft = state.preview }
            presets = state.presets.filter { !$0.key.isEmpty && $0.key.count <= 32 && $0.value.valid }
            if firstVisit, let initialPreset, let layout = presets[initialPreset] {
                draft = layout
                name = ""
            }
        }
        .onChange(of: saved) { data in
            guard let state = try? JSONDecoder().decode(AstralLayoutStore.self, from: data) else { return }
            presets = state.presets.filter { !$0.key.isEmpty && $0.key.count <= 32 && $0.value.valid }
        }
        .onChange(of: draft) { _ in _ = persist() }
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
            saved = try JSONEncoder().encode(AstralLayoutStore(preview: draft, presets: presets))
            return true
        } catch {
            message = "Could not save the preview."
            return false
        }
    }

    private func capability(_ name: String, ready: Bool, missing: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ready ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(ready ? Color.green : Color.secondary)
            Text(ready ? "\(name) ready" : "\(name) needs: \(missing)")
                .font(.footnote)
                .foregroundStyle(ready ? Color.secondary : Color.orange)
        }
    }

    @MainActor
    private func applyToDevice() async {
        guard !applying else { return }
        applying = true
        defer { applying = false }
        let result = await AstralLayoutBackend.apply(draft)
        report = result
        AstralLayoutBackend.present(result, mgr: mgr)
    }

    private var mockup: some View {
        let tint = Color(hue: draft.tint, saturation: 0.7, brightness: 0.85)
        return VStack(spacing: 12) {
            Capsule().fill(.black.opacity(0.8)).frame(width: 48, height: 10)
            Grid(horizontalSpacing: 10, verticalSpacing: 7) {
                ForEach(0..<draft.rows, id: \.self) { row in
                    GridRow {
                        ForEach(0..<draft.columns, id: \.self) { column in
                            AstralGlyph(index: row * draft.columns + column, tint: tint)
                        }
                    }
                }
            }
            if draft.dock {
                HStack(spacing: 12) {
                    ForEach(0..<4, id: \.self) { index in
                        AstralGlyph(index: index + 3, tint: tint)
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
        .overlay { RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.25), lineWidth: 1) }
        .shadow(color: tint.opacity(0.28), radius: 14, y: 5)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of \(draft.columns) columns and \(draft.rows) rows")
    }
}

struct AstralLibrary: View {
    @EnvironmentObject private var mgr: laramgr
    @AppStorage("lara.appearance.preview.v1") private var saved = Data()
    @State private var search = ""
    @State private var removal: String?
    @State private var applyingKey: String?

    private var layouts: [String: AppearanceDraft] {
        guard let state = try? JSONDecoder().decode(AstralLayoutStore.self, from: saved) else { return [:] }
        return state.presets.filter { $0.value.valid }
    }

    private var canApply: Bool {
        (mgr.rcready && mgr.sbProc != nil && mgr.sbProc?.isBroken == false) || mgr.vfsready || mgr.sbxready
    }

    var body: some View {
        let all = layouts
        let keys = all.keys.filter { search.isEmpty || $0.localizedCaseInsensitiveContains(search) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return List {
            Section {
                NavigationLink {
                    AppearanceWorkbench()
                } label: {
                    AstralRow("Open Astral Studio", "wand.and.stars", detail: "Create a new layout")
                }
            }
            Section {
                if all.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "square.stack.3d.up")
                            .font(.largeTitle).foregroundStyle(Color.accentColor)
                        Text("Your first layout").font(.headline)
                        Text("Open Astral Studio, adjust the preview, then give it a name and save it here.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                } else if keys.isEmpty {
                    Button("No matches. Clear search") { search = "" }
                }
                ForEach(keys, id: \.self) { key in
                    if let layout = all[key] {
                        NavigationLink {
                            AppearanceWorkbench(preset: key)
                        } label: {
                            HStack(spacing: 14) {
                                AstralMiniature(columns: layout.columns, rows: layout.rows, dock: layout.dock)
                                    .frame(width: 50, height: 62)
                                    .background(Color(hue: layout.tint, saturation: 0.72, brightness: 0.78).gradient,
                                                in: RoundedRectangle(cornerRadius: 12))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(key).font(.headline)
                                    Text(summary(layout)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if applyingKey == key {
                                    ProgressView()
                                }
                            }
                        }
                        .swipeActions(edge: .leading, allowsFullSwipe: false) {
                            Button {
                                apply(key, layout)
                            } label: {
                                Label("Apply", systemImage: "checkmark.circle")
                            }
                            .tint(.green)
                            .disabled(applyingKey != nil || !canApply)
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) { removal = key }
                        }
                        .contextMenu {
                            Button {
                                apply(key, layout)
                            } label: {
                                Label("Apply to Device", systemImage: "checkmark.circle")
                            }
                            .disabled(applyingKey != nil || !canApply)
                            ShareLink(item: "\(key) · Astral Studio\n\(summary(layout))\nGlass: \(layout.glass ? "On" : "Off")\nTint: \(Int((layout.tint * 100).rounded()))%")
                            Button("Delete", role: .destructive) { removal = key }
                        }
                    }
                }
            } header: {
                Text("Saved layouts")
            } footer: {
                if !canApply {
                    Text("Run Exploit and initialize System and/or RemoteCall on Home before applying a layout.")
                } else {
                    Text("Swipe right on a layout or long press it to apply it to your device.")
                }
            }
        }
        .astralSurface()
        .navigationTitle("Library")
        .astralSearch()
        .searchable(text: $search, prompt: "Find a layout")
        .confirmationDialog("Delete this saved layout?", isPresented: Binding(
            get: { removal != nil },
            set: { if !$0 { removal = nil } }
        ), titleVisibility: .visible, presenting: removal) { key in
            Button("Delete \(key)", role: .destructive) {
                guard var state = try? JSONDecoder().decode(AstralLayoutStore.self, from: saved) else { return }
                state.presets.removeValue(forKey: key)
                if let data = try? JSONEncoder().encode(state) { saved = data }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @MainActor
    private func apply(_ key: String, _ layout: AppearanceDraft) {
        guard applyingKey == nil else { return }
        applyingKey = key
        Task { @MainActor in
            let report = await AstralLayoutBackend.apply(layout)
            applyingKey = nil
            AstralLayoutBackend.present(report, mgr: mgr)
        }
    }

    private func summary(_ layout: AppearanceDraft) -> String {
        "\(layout.columns) × \(layout.rows) · \(layout.dock ? "Dock visible" : "Dock hidden")"
    }
}

private struct AstralGlyph: View {
    let index: Int
    let tint: Color
    private static let icons = ["sun.max.fill", "message.fill", "camera.fill", "music.note",
                                "cloud.fill", "map.fill", "clock.fill", "heart.fill", "star.fill"]

    var body: some View {
        Image(systemName: Self.icons[index % Self.icons.count])
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(index.isMultiple(of: 3) ? tint : Color.white)
            .frame(width: 20, height: 20)
            .background((index.isMultiple(of: 3) ? Color.white : Color.black.opacity(0.42)).gradient,
                        in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

private struct AstralMiniature: View {
    let columns: Int
    let rows: Int
    let dock: Bool

    var body: some View {
        Canvas { context, size in
            let dx = (size.width - 12) / CGFloat(columns)
            let dy = (size.height - (dock ? 22 : 12)) / CGFloat(rows)
            let side = min(dx, dy) * 0.72
            for row in 0..<rows {
                for column in 0..<columns {
                    let x = 6 + CGFloat(column) * dx + (dx - side) / 2
                    let y = 6 + CGFloat(row) * dy + (dy - side) / 2
                    let tile = CGRect(x: x, y: y, width: side, height: side)
                    context.fill(Path(roundedRect: tile, cornerRadius: 1), with: .color(.white.opacity(0.9)))
                }
            }
            if dock {
                let bar = CGRect(x: 6, y: size.height - 12, width: size.width - 12, height: 6)
                context.fill(Path(roundedRect: bar, cornerRadius: 3), with: .color(.white.opacity(0.55)))
            }
        }
        .accessibilityHidden(true)
    }
}

enum AstralPresetIndex {
    static func names(in data: Data) -> [String] {
        guard let state = try? JSONDecoder().decode(AstralLayoutStore.self, from: data) else { return [] }
        return state.presets.filter { $0.value.valid }.keys.sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }
}
