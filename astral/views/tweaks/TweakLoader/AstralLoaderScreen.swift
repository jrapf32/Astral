import Combine
import SwiftUI

/// Owns the TweakLoader session so the UI and RemoteCall auto-apply share the
/// same saved library and host state.
@MainActor
final class LaraTweakLoaderSessionStore {
    static let shared = LaraTweakLoaderSessionStore()
    private(set) var session: LoaderSession?
    private init() {}

    func load() throws -> LoaderSession {
        if let session { return session }
        let directory = URL.applicationSupportDirectory.appendingPathComponent("TweakLoader")
        let host = LaraTweakHost(runner: LaraSpringBoard(mgr: .shared))
        let loaded = try LoaderSession(host: host, directory: directory)
        session = loaded
        return loaded
    }

    func autoApply() async {
        do {
            let loaded = try load()
            guard !loaded.applying else { return }
            try await loaded.applySavedForRemoteCall()
            laramgr.shared.logmsg("(auto-apply) Tweak Loader configuration applied")
        } catch {
            laramgr.shared.logmsg("(auto-apply) Tweak Loader failed: \(error.localizedDescription)")
        }
    }
}

/// Uses the Tweaks tab's existing navigation stack. The session owns its host
/// and survives sheet presentation without a global manager or app entry point.
struct LaraLoaderScreen: View {
    @State private var session: LoaderSession?
    @State private var error: String?

    var body: some View {
        Group {
            if let session {
                TweakLoaderView(session: session) {
                    LaraLoaderCapabilities(session: session, copyIcons: LaraTweakHost.copyIcons)
                }
            } else if let error {
                VStack(spacing: 16) {
                    Label("Library unavailable", systemImage: "exclamationmark.folder")
                        .font(.headline)
                    Text(error).foregroundStyle(.secondary).textSelection(.enabled)
                    Text("Your saved library has not been reset.").font(.footnote)
                    Button("Retry", action: open)
                }
                .padding()
            } else {
                ProgressView("Loading tweaks…").onAppear(perform: open)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .astralSurface()
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: open)
        .onReceive(laramgr.shared.$rcready.removeDuplicates().dropFirst()) { _ in
            session?.objectWillChange.send()
        }
    }

    private func open() {
        if let existing = LaraTweakLoaderSessionStore.shared.session {
            session = existing
            error = nil
            return
        }
        do {
            session = try LaraTweakLoaderSessionStore.shared.load()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}
