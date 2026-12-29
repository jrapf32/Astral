import Foundation

// Thin wrapper around the FilzaJailed27 sandbox-escape / ownership code.
// The actual implementation lives in lara/filza/ (copied from FilzaJailed27).
// UI remains the custom LaraFileExplorer.

@_silgen_name("terminus_sandbox_escape")
func terminus_sandbox_escape() -> Int32

@_silgen_name("terminus_consume_cached_tokens")
func terminus_consume_cached_tokens() -> Bool

@_silgen_name("terminus_os_supported")
func terminus_os_supported() -> Bool

@_silgen_name("terminus_take_ownership")
func terminus_take_ownership(_ paths: NSArray) -> Int32

@_silgen_name("terminus_last_status")
func terminus_last_status() -> UnsafePointer<CChar>?

enum FilzaBackend {
    static var isSupported: Bool { terminus_os_supported() }

    static func escapeSandbox() -> Bool {
        if terminus_consume_cached_tokens() { return true }
        return terminus_sandbox_escape() == 0
    }

    static func takeOwnership(of paths: [String]) -> Int {
        Int(terminus_take_ownership(paths as NSArray))
    }

    static var lastStatus: String {
        guard let c = terminus_last_status() else { return "" }
        return String(cString: c)
    }
}
