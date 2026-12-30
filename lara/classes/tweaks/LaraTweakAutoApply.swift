import Foundation

/// Re-applies saved tweaks after RemoteCall initializes on SpringBoard.
@MainActor
enum LaraTweakAutoApply {
    private static var running = false

    nonisolated static func schedule(manager: laramgr) {
        Task { @MainActor in
            await run(manager: manager)
        }
    }

    @MainActor
    private static func run(manager: laramgr) async {
        guard !running else { return }
        running = true
        defer { running = false }

        await LaraTweakLoaderSessionStore.shared.autoApply()
        await applyCustomTweaks(manager: manager)
    }

    @MainActor
    private static func applyCustomTweaks(manager: laramgr) async {
        let store = LaraTweakStore.shared
        for tweak in LaraTweakRegistry.shared.tweaks where store.isEnabled(tweak.id) {
            let context = LaraTweakContext(
                definition: tweak,
                enabled: true,
                values: store.values(for: tweak),
                manager: manager
            )
            do {
                try await tweak.run(context)
                manager.logmsg("(auto-apply) \(tweak.name) applied")
            } catch {
                manager.logmsg("(auto-apply) \(tweak.name) failed: \(error.localizedDescription)")
                LaraTweakRuntime.shared.recordError(id: tweak.id,
                                                    message: error.localizedDescription)
            }
        }
    }
}
