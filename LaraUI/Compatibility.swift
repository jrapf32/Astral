import SwiftUI
import UIKit

// Minimal compatibility layer so original tweak views compile in the LaraUI target.
// These are stubs; real implementations live in the original lara classes.

public func doubleSystemVersion() -> Double {
    let ver = ProcessInfo.processInfo.operatingSystemVersion
    return Double(ver.majorVersion) + Double(ver.minorVersion) / 100.0
}

public struct HeaderLabel: View {
    var text: String
    var icon: String
    public init(text: String, icon: String) {
        self.text = text
        self.icon = icon
    }
    public var body: some View {
        Label(text, systemImage: icon)
            .font(.headline)
    }
}

@MainActor
public class Alertinator {
    public static let shared = Alertinator()
    public func alert(title: String, body: String, showCancel: Bool = true) {
        // No-op in UI build; real alerts come from the original PartyUI stack
    }
    public func alert(title: String, body: String, showCancel: Bool = true, actionLabel: String = "OK", action: @escaping () -> Void) {
        // No-op
    }
}

public class laramgr: ObservableObject {
    public static let shared = laramgr()
    public func respring() { /* stub */ }
    public func lara_overwritefile(target: String, data: Data) -> (ok: Bool, error: String?) {
        // Stub: real overwrite requires the original laramgr + exploit path
        return (false, "Not implemented in UI build")
    }
    public func logmsg(_ msg: String) { print(msg) }
}
