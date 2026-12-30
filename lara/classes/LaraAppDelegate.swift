import UIKit

final class LaraAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if let item = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
            _ = handleShortcut(item)
        }
        return true
    }

    func application(_ application: UIApplication,
                     performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        completionHandler(handleShortcut(shortcutItem))
    }

    @discardableResult
    private func handleShortcut(_ item: UIApplicationShortcutItem) -> Bool {
        guard let target = LaraMilkyWayShortcut.target(from: item.type) else { return false }
        guard laramgr.shared.rcready else {
            laramgr.shared.logmsg("(milkyway) shortcut opened before RemoteCall is ready")
            return false
        }
        Task { @MainActor in
            do {
                try await LaraMilkyWayController.openApp(target, manager: laramgr.shared)
                // Return to Home so the new floating window is visible instead
                // of leaving Astral covering it.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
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
