import SwiftUI
import QuickLook
import UniformTypeIdentifiers

struct SettingsFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data
    init(_ settings: Preferences) throws {
        data = try JSONEncoder().encode(settings)
    }
    init(configuration: ReadConfiguration) throws {
        guard let file = configuration.file.regularFileContents else { throw CocoaError(.fileReadUnknown) }
        data = file
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupView: View {
    @EnvironmentObject private var studio: Studio
    @State private var exporting = false
    @State private var importing = false
    @State private var document: SettingsFile?
    @State private var pending: Preferences?
    @State private var confirm = false
    @State private var status = ""
    var body: some View {
        Form {
            Section {
                Button("Export JSON") {
                    do {
                        document = try SettingsFile(studio.config)
                        exporting = true
                    } catch { failure() }
                }
                Button("Import JSON") { importing = true }
            } footer: {
                Text("Includes appearance, favorites, haptics and presets. Files, device information, logs and the app icon are excluded.")
            }
            if !status.isEmpty { Text(status) }
        }
        .fileExporter(isPresented: $exporting, document: document, contentType: .json, defaultFilename: "Lara-settings") { result in
            switch result {
            case .success: status = "Exported settings."; studio.record("Exported settings")
            case .failure: status = "Could not export settings."; studio.record(status, .error)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                let data = try handle.read(upToCount: Preferences.limit + 1) ?? Data()
                pending = try Preferences.decode(data)
                confirm = true
            } catch { failure() }
        }
        .confirmationDialog("Replace your settings and saved presets?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Replace settings", role: .destructive) {
                if let pending {
                    studio.config = pending
                    studio.record("Imported settings")
                    status = "Imported settings."
                }
                pending = nil
            }
            Button("Cancel", role: .cancel) { pending = nil }
        } message: {
            Text("Incoming presets: \(pending?.saved.count ?? 0). Export your current settings first to keep a backup.")
        }
    }
    private func failure() {
        pending = nil
        status = "Could not read this configuration. Choose a valid Lara UI export under 256 KiB."
        studio.record("Configuration rejected", .warning)
    }
}

struct LocalFiles: View {
    @EnvironmentObject private var studio: Studio
    @State private var files: [URL] = []
    @State private var importing = false
    @State private var preview: URL?
    @State private var problem = ""
    @State private var busy = false
    @State private var deleting: URL?

    var body: some View {
        List {
            Section {
                Button { importing = true } label: {
                    Label("Import a copy", systemImage: "square.and.arrow.down")
                }.disabled(busy)
                StudioLink(screen: .backup)
                if busy { ProgressView("Importing…") }
                if !problem.isEmpty { Text(problem).foregroundStyle(.secondary) }
            } footer: {
                Text("Only copies in Lara’s Documents folder are listed here.")
            }
            Section("On this device") {
                if files.isEmpty { Text("No imported files").foregroundStyle(.secondary) }
                ForEach(files, id: \.self) { url in
                    HStack {
                        Button {
                            if QLPreviewController.canPreview(url as NSURL) { preview = url }
                            else { problem = "No preview available. Use Share to open this file in another app." }
                        } label: {
                            Label(url.lastPathComponent, systemImage: "doc")
                        }
                        Spacer()
                        ShareLink(item: url) { Image(systemName: "square.and.arrow.up") }
                    }
                    .buttonStyle(.borderless)
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Delete", role: .destructive) { deleting = url }
                    }
                }
            }
        }
        .onAppear { refresh() }
        .refreshable { refresh() }
        .quickLookPreview($preview)
        .confirmationDialog("Delete this local copy?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { url in
            Button("Delete " + url.lastPathComponent, role: .destructive) {
                do { try FileManager.default.removeItem(at: url); refresh() }
                catch { problem = error.localizedDescription }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard !busy else { return }
            busy = true
            Task { @MainActor in
                defer { busy = false }
                do {
                    let url = try result.get()
                    try await Task.detached(priority: .userInitiated) {
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
                        guard info.isRegularFile == true, info.isSymbolicLink != true else { throw CocoaError(.fileReadUnsupportedScheme) }
                        let target = URL.documentsDirectory.appendingPathComponent(url.lastPathComponent)
                        try FileManager.default.copyItem(at: url, to: target)
                    }.value
                    problem = ""
                    refresh()
                    studio.record("Imported a local file")
                } catch {
                    problem = error.localizedDescription
                    studio.record("File import failed", .warning)
                }
            }
        }
    }

    private func refresh() {
        do {
            let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
            files = try FileManager.default.contentsOfDirectory(at: .documentsDirectory, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
                .filter {
                    let info = try? $0.resourceValues(forKeys: keys)
                    return info?.isRegularFile == true && info?.isSymbolicLink != true
                }
                .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        } catch { problem = error.localizedDescription }
    }
}
