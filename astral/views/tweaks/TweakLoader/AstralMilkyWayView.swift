import SwiftUI

struct LaraMilkyWayAccessory: View {
    var body: some View {
        NavigationLink {
            LaraMilkyWayAppPicker()
        } label: {
            AstralRow("Open App in Window", "macwindow.badge.plus",
                      detail: "Choose an installed app or bundle ID")
        }
    }
}

private enum MilkyWayPlacement: Int32, CaseIterable, Identifiable {
    case floating = 0
    case verticalSplit = 6
    case horizontalSplit = 7
    case autoSplit = 3

    var id: Int32 { rawValue }
    var title: String {
        switch self {
        case .floating: return "Floating Window"
        case .verticalSplit: return "Vertical Split"
        case .horizontalSplit: return "Horizontal Split"
        case .autoSplit: return "Automatic Split"
        }
    }
}

private struct LaraMilkyWayAppPicker: View {
    @ObservedObject private var manager = laramgr.shared
    @Environment(\.dismiss) private var dismiss
    @State private var apps: [(bundle: String, name: String)] = []
    @State private var search = ""
    @State private var manualBundle = ""
    @State private var placement: MilkyWayPlacement = .floating
    @State private var scaleToFit = true
    @State private var landscape = false
    @State private var opening: String?
    @State private var failure: String?

    private var filteredApps: [(bundle: String, name: String)] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedCaseInsensitiveContains(query) ||
            $0.bundle.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        List {
            Section {
                Picker("Placement", selection: $placement) {
                    ForEach(MilkyWayPlacement.allCases) { option in
                        if option == .floating || !LaraMilkyWayFeatures.splitsEnabled {
                            Text(option.title).tag(option)
                        } else {
                            Label("\(option.title) (Unstable)", systemImage: "exclamationmark.triangle.fill")
                                .tag(option)
                        }
                    }
                }
                Toggle("Scale app to window", isOn: $scaleToFit)
                Toggle("Landscape orientation", isOn: $landscape)
            } header: {
                Text("Zetsu Multitasking")
            } footer: {
                Text("Vertical Split places the next app in the left or right half. Horizontal Split places it in the top or bottom half. Automatic Split picks the axis for the current screen orientation. Landscape rotates the hosted scene; you can also rotate an open window from its blue title-bar control.")
            }

            Section {
                HStack {
                    TextField("Bundle ID", text: $manualBundle)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button("Open") {
                        open(manualBundle.trimmingCharacters(in: .whitespacesAndNewlines))
                    }
                    .disabled(manualBundle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || opening != nil)
                }
            } header: {
                Text("Open by Bundle ID")
            } footer: {
                Text("MilkyWay also opens a window when you long-press an app card in the App Switcher.")
            }

            Section {
                if apps.isEmpty {
                    Text("No installed apps were found. Enter a bundle ID above.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(filteredApps, id: \.bundle) { app in
                        Button {
                            open(app.bundle)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(app.name)
                                    Text(app.bundle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if opening == app.bundle {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(opening != nil)
                    }
                }
            } header: {
                Text("Installed Apps")
            }

            if let failure {
                Section {
                    Text(failure)
                        .foregroundStyle(.red)
                }
            }
        }
        .astralSurface()
        .searchable(text: $search, prompt: "Search apps")
        .navigationTitle("Open in Window")
        .onAppear(perform: loadApps)
    }

    private func loadApps() {
        guard apps.isEmpty else { return }
        let list = manager.getAppList() ?? [:]
        apps = list.map { bundle, info in
            let name = info.displayName.isEmpty ? info.bundleName : info.displayName
            return (bundle, name.isEmpty ? bundle : name)
        }
        .filter { !$0.bundle.hasPrefix("com.apple.springboard") }
        .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func open(_ bundle: String) {
        guard !bundle.isEmpty, opening == nil else { return }
        opening = bundle
        failure = nil
        Task { @MainActor in
            defer { opening = nil }
            do {
                try await LaraMilkyWayController.openApp(
                    bundle,
                    manager: manager,
                    mode: placement.rawValue,
                    scaleOverride: scaleToFit ? 1 : 0,
                    orientation: landscape ? 3 : 0
                )
                dismiss()
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
