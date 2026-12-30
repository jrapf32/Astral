import Foundation

enum LaraMilkyWayFeatures {
    /// Must match MW_SPLITS_ENABLED in MilkyWayTweak.m.
    static let splitsEnabled = false
}

enum LaraMilkyWayShortcut {
    static let prefix = "com.astral.milkyway.open."
    static let splitPrefix = "com.astral.milkyway.split."

    enum Action {
        case open(String)
        case split(String)
    }

    static func action(from type: String) -> Action? {
        if type.hasPrefix(prefix) {
            let bundle = String(type.dropFirst(prefix.count))
            return bundle.isEmpty ? nil : .open(bundle)
        }
        if LaraMilkyWayFeatures.splitsEnabled && type.hasPrefix(splitPrefix) {
            let bundle = String(type.dropFirst(splitPrefix.count))
            return bundle.isEmpty ? nil : .split(bundle)
        }
        return nil
    }

    static func target(from type: String) -> String? {
        guard case .open(let bundle) = action(from: type) else { return nil }
        return bundle
    }
}

/// Runtime hooks for the built-in MilkyWay Reborn TweakLoader plugin.
/// The floating windows, scene hosting, gestures and host views live in
/// `MilkyWayTweak.m`; this controller owns the live ticker and actions.
@MainActor
enum LaraMilkyWayController {
    static let tweakID = "lara.milkyway"
    static let name = "MilkyWay Reborn"

    static func startTicker(manager: laramgr) {
        LaraTweakRuntime.shared.start(
            id: tweakID,
            name: name,
            interval: 1.0 / 60.0,
            background: true,
            manager: manager
        ) { _ in
            mw_tick()
        }
    }

    static func stopTicker() {
        LaraTweakRuntime.shared.stop(id: tweakID)
    }

    static func openApp(_ bundle: String, manager: laramgr,
                        mode: Int32 = 0,
                        scaleOverride: Int32 = -1,
                        orientation: Int32 = 0) async throws {
        let trimmed = bundle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LoaderError("Enter an app bundle ID first.") }
        try await run(manager: manager, name: "MilkyWay · Open App") { _ in
            trimmed.withCString { mw_open_app_mode($0, nil, mode, scaleOverride, orientation) }
        }
    }

    static func beginSplitTarget(_ bundle: String, manager: laramgr) async throws {
        guard LaraMilkyWayFeatures.splitsEnabled else {
            throw LoaderError("Split View is disabled.")
        }
        let trimmed = bundle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LoaderError("Missing split app bundle ID.") }
        try await run(manager: manager, name: "MilkyWay · Pick Split App") { _ in
            trimmed.withCString { mw_begin_split_target($0, nil) }
        }
    }

    static func rotateWindow(_ bundle: String, manager: laramgr) async throws {
        let trimmed = bundle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw LoaderError("Enter an app bundle ID first.") }
        try await run(manager: manager, name: "MilkyWay · Rotate Pane") { _ in
            trimmed.withCString { mw_rotate_window($0) }
        }
    }

    static func setWindowsHidden(_ hidden: Bool, manager: laramgr) async throws {
        try await run(manager: manager,
                      name: hidden ? "MilkyWay · Hide Windows" : "MilkyWay · Show Windows") { _ in
            mw_set_windows_hidden(hidden)
        }
    }

    static func windowsHidden(manager: laramgr) async -> Bool {
        var hidden = false
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            CyanideHomeRuntime.runSpringBoardWithSession(
                manager,
                name: "MilkyWay · Window Visibility",
                work: { _ in
                    hidden = mw_windows_hidden()
                    return true
                }
            ) { _ in continuation.resume() }
        }
        return hidden
    }

    static func closeAll(manager: laramgr) async throws {
        try await run(manager: manager, name: "MilkyWay · Close All") { _ in
            mw_close_all_windows()
        }
    }

    @discardableResult
    static func returnToHome(manager: laramgr) async -> Bool {
        let ok = await withCheckedContinuation { continuation in
            CyanideHomeRuntime.runSpringBoardWithSession(
                manager,
                name: "MilkyWay · Return Home",
                work: { _ in mw_return_to_home() }
            ) { continuation.resume(returning: $0) }
        }
        return ok
    }

    private static func run(manager: laramgr, name: String,
                            work: @escaping (RemoteCall) -> Bool) async throws {
        let ok = await withCheckedContinuation { continuation in
            CyanideHomeRuntime.runSpringBoardWithSession(manager, name: name, work: work) {
                continuation.resume(returning: $0)
            }
        }
        guard ok else {
            let detail = manager.rcLastError
            throw LoaderError((detail?.isEmpty == false ? detail : nil)
                ?? "\(name) failed. Check Astral’s log.")
        }
    }
}
