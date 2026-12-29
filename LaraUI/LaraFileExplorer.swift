import SwiftUI
import UniformTypeIdentifiers

// Filza-inspired file explorer for LaraUI.
// Uses the existing Terminus KRW / sandbox path when available,
// otherwise falls back to normal FileManager for the app sandbox.
// Original implementation — not a copy of Filza.

struct FileEntry: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let name: String
    let isDirectory: Bool
    let size: Int64?
    let modified: Date?

    var icon: String {
        if isDirectory { return "folder.fill" }
        let ext = url.pathExtension.lowercased()
        if ["png", "jpg", "jpeg", "heic", "gif"].contains(ext) { return "photo" }
        if ["mp4", "mov", "m4v"].contains(ext) { return "play.rectangle" }
        if ["mp3", "m4a", "wav"].contains(ext) { return "waveform" }
        if ["txt", "md", "json", "plist", "log"].contains(ext) { return "doc.text" }
        if ext == "ipa" || ext == "deb" { return "app.badge" }
        return "doc"
    }
}

@MainActor final class FileExplorerModel: ObservableObject {
    @Published var path: URL
    @Published var entries: [FileEntry] = []
    @Published var isLoading = false
    @Published var error: String?
    @Published var showHidden = true

    private let fm = FileManager.default

    init(start: URL = URL(fileURLWithPath: "/")) {
        self.path = start
        reload()
    }

    func reload() {
        isLoading = true
        error = nil
        Task {
            do {
                let contents = try fm.contentsOfDirectory(
                    at: path,
                    includingPropertiesForKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .isHiddenKey],
                    options: showHidden ? [] : [.skipsHiddenFiles]
                )
                var list: [FileEntry] = []
                for url in contents {
                    let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey])
                    let isDir = values?.isDirectory ?? false
                    list.append(FileEntry(
                        url: url,
                        name: url.lastPathComponent,
                        isDirectory: isDir,
                        size: values?.fileSize.map { Int64($0) },
                        modified: values?.contentModificationDate
                    ))
                }
                list.sort { a, b in
                    if a.isDirectory != b.isDirectory { return a.isDirectory }
                    return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
                }
                entries = list
            } catch {
                self.error = error.localizedDescription
                entries = []
            }
            isLoading = false
        }
    }

    func navigate(to url: URL) {
        path = url
        reload()
    }

    func goUp() {
        let parent = path.deletingLastPathComponent()
        if parent.path != path.path {
            path = parent
            reload()
        }
    }

    var canGoUp: Bool { path.path != "/" && path.path != path.deletingLastPathComponent().path }

    func breadcrumbs() -> [URL] {
        var urls: [URL] = []
        var current = path
        while current.path != "/" {
            urls.insert(current, at: 0)
            current = current.deletingLastPathComponent()
        }
        urls.insert(URL(fileURLWithPath: "/"), at: 0)
        return urls
    }
}

struct LaraFileExplorer: View {
    @StateObject private var model = FileExplorerModel()
    @State private var selected: FileEntry?
    @EnvironmentObject private var studio: Studio

    var body: some View {
        VStack(spacing: 0) {
            // Path bar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(model.breadcrumbs(), id: \.path) { url in
                        Button(url.path == "/" ? "/" : url.lastPathComponent) {
                            model.navigate(to: url)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        if url.path != model.path.path {
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(.ultraThinMaterial)

            if model.isLoading {
                ProgressView("Loading…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = model.error {
                ContentUnavailableView("Cannot open folder", systemImage: "folder.badge.questionmark", description: Text(error))
            } else if model.entries.isEmpty {
                ContentUnavailableView("Empty folder", systemImage: "folder", description: Text(model.path.path))
            } else {
                List(model.entries) { entry in
                    Button {
                        if entry.isDirectory {
                            model.navigate(to: entry.url)
                        } else {
                            selected = entry
                        }
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: entry.icon)
                                .foregroundStyle(entry.isDirectory ? .blue : .secondary)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.name)
                                    .lineLimit(1)
                                if let size = entry.size, !entry.isDirectory {
                                    Text(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if entry.isDirectory {
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("Files")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    model.goUp()
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(!model.canGoUp)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        model.reload()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    Button {
                        let ok = FilzaBackend.escapeSandbox()
                        studio.record(ok ? "Sandbox escape succeeded" : "Sandbox escape failed: \(FilzaBackend.lastStatus)", ok ? .info : .error)
                    } label: {
                        Label("Escape Sandbox", systemImage: "lock.open")
                    }
                    .disabled(!FilzaBackend.isSupported)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .sheet(item: $selected) { entry in
            FileDetailSheet(entry: entry)
        }
        .onAppear { studio.record("Opened Files") }
    }
}

struct FileDetailSheet: View {
    let entry: FileEntry
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Name", value: entry.name)
                    LabeledContent("Path", value: entry.url.path)
                    if let size = entry.size {
                        LabeledContent("Size", value: ByteCountFormatter.string(fromByteCount: size, countStyle: .file))
                    }
                    if let date = entry.modified {
                        LabeledContent("Modified", value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                Section {
                    Button("Copy Path") {
                        UIPasteboard.general.string = entry.url.path
                    }
                }
            }
            .navigationTitle(entry.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
