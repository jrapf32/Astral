import SwiftUI

struct DarkBoardRealView: View {
    @StateObject private var manager = IconThemeManager.shared
    @StateObject private var gallery = IconThemeGalleryManager.shared
    @State private var status = "Ready"
    @State private var busy = false

    var body: some View {
        List {
            Section {
                Button(busy ? "Applying…" : "Apply Icon Themes") {
                    apply()
                }
                .disabled(busy)
                Text(status).font(.footnote).foregroundStyle(.secondary)
            }
            Section("Gallery") {
                if gallery.isLoading {
                    ProgressView()
                } else if let error = gallery.loadError {
                    Text(error).foregroundStyle(.red)
                    Button("Retry") { Task { await gallery.loadThemes(forceRefresh: true) } }
                } else {
                    ForEach(gallery.themes) { theme in
                        Text(theme.name)
                    }
                }
            }
        }
        .task { await gallery.loadThemes() }
    }

    private func apply() {
        busy = true
        status = "Applying…"
        Task {
            do {
                let errors = try manager.applyThemes()
                status = errors.isEmpty ? "Applied successfully" : "Applied with errors: \(errors.joined(separator: ", "))"
            } catch {
                status = "Failed: \(error.localizedDescription)"
            }
            busy = false
        }
    }
}
