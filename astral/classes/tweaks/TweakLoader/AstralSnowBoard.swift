import Foundation

/// Direct Tweak SDK bridge for applying an in-memory icon theme to SpringBoard.
/// This bypasses SnowBoard Lite theme import/manifest/selection entirely.
enum LaraIconThemeBridge {
    static func apply(_ images: [String: Data], on proc: RemoteCall) -> Bool {
        let raw = Unmanaged.passUnretained(proc).toOpaque()
        return cy_icon_theme_apply(raw, images as NSDictionary)
    }

    static func restore(on proc: RemoteCall) -> Bool {
        let raw = Unmanaged.passUnretained(proc).toOpaque()
        return cy_icon_theme_stop(raw)
    }
}
