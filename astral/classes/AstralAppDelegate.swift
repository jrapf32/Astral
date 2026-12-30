import UIKit

final class LaraAppDelegate: NSObject, UIApplicationDelegate {
    static func cleanupKernelAccessForExit() {
        _ = ds_suspend_kernel_access()
        _ = ds_deinit()
    }

    func applicationWillTerminate(_ application: UIApplication) {
        // Never let the process exit while the Terminus socket carrier still
        // has its fake receive queue installed; closing that socket panics in
        // sbflush().
        LaraAppDelegate.cleanupKernelAccessForExit()
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(
            name: "Default Configuration",
            sessionRole: connectingSceneSession.role
        )
        if connectingSceneSession.role == .windowApplication {
            configuration.delegateClass = LaraSceneDelegate.self
        }
        return configuration
    }
}

final class LaraSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        if let item = connectionOptions.shortcutItem {
            _ = handleShortcut(item)
        }
    }

    func windowScene(_ windowScene: UIWindowScene,
                     performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        completionHandler(handleShortcut(shortcutItem))
    }

    @discardableResult
    private func handleShortcut(_ item: UIApplicationShortcutItem) -> Bool {
        guard let action = LaraMilkyWayShortcut.action(from: item.type) else { return false }
        guard laramgr.shared.rcready else {
            laramgr.shared.logmsg("(milkyway) shortcut opened before RemoteCall is ready")
            return false
        }
        Task { @MainActor in
            do {
                switch action {
                case .open(let target):
                    laramgr.shared.logmsg("(milkyway) shortcut open \(target)")
                    try await LaraMilkyWayController.openApp(target, manager: laramgr.shared)
                case .split(let target):
                    laramgr.shared.logmsg("(milkyway) shortcut split pick \(target)")
                    try await LaraMilkyWayController.beginSplitTarget(target, manager: laramgr.shared)
                }
                // Background activation should leave Astral hidden; only send a
                // Home press if Astral actually came to the foreground, so an
                // already-visible Home Screen is not pushed back to page one.
                if UIApplication.shared.applicationState != .background {
                    if await LaraMilkyWayController.returnToHome(manager: laramgr.shared) {
                        return
                    }
                    // Fall back to UIKit's private background selector if SpringBoard
                    // did not expose a home-button selector on this build.
                    for name in ["suspend", "_suspend"] {
                        let suspend = NSSelectorFromString(name)
                        if UIApplication.shared.responds(to: suspend) {
                            UIApplication.shared.perform(suspend)
                            break
                        }
                    }
                }
            } catch {
                laramgr.shared.logmsg("(milkyway) shortcut failed: \(error.localizedDescription)")
            }
        }
        return true
    }
}
