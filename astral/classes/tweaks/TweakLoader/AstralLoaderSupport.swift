import Foundation
import SwiftUI
import Combine

// C bindings implemented in lara/classes/cyanide_status
@_silgen_name("cy_set_var_rw")
func cy_set_var_rw(_ ready: Int32)

@_silgen_name("cy_sbl_apply")
func cy_sbl_apply(_ proc: UnsafeMutableRawPointer?) -> Bool
@_silgen_name("cy_sbl_stop")
func cy_sbl_stop(_ proc: UnsafeMutableRawPointer?) -> Bool
@_silgen_name("cy_sbl_import_folder")
func cy_sbl_import_folder(_ path: UnsafePointer<CChar>?, _ name: UnsafePointer<CChar>?, _ errOut: UnsafeMutablePointer<CChar>?, _ errLen: Int) -> Bool
@_silgen_name("cy_sbl_import_archive")
func cy_sbl_import_archive(_ path: UnsafePointer<CChar>?, _ name: UnsafePointer<CChar>?, _ errOut: UnsafeMutablePointer<CChar>?, _ errLen: Int) -> Bool
@_silgen_name("cy_sbl_has_selected")
func cy_sbl_has_selected() -> Bool
@_silgen_name("cy_icon_theme_apply")
func cy_icon_theme_apply(_ proc: UnsafeMutableRawPointer?, _ images: NSDictionary?) -> Bool
@_silgen_name("cy_icon_theme_stop")
func cy_icon_theme_stop(_ proc: UnsafeMutableRawPointer?) -> Bool
@_silgen_name("cy_sbl_selected_name")
func cy_sbl_selected_name(_ out: UnsafeMutablePointer<CChar>?, _ outLen: Int)

func cyCStringBuffer(_ capacity: Int = 512) -> [CChar] {
    [CChar](repeating: 0, count: capacity)
}

func cyString(from buffer: [CChar]) -> String {
    String(cString: buffer)
}

func cySyncVarRW(_ mgr: laramgr) {
    cy_set_var_rw((mgr.sbxready || mgr.vfsready) ? 1 : 0)
}

private func chLogTrampoline(_ msg: UnsafePointer<CChar>?) {
    guard let msg else { return }
    let line = String(cString: msg)
    DispatchQueue.main.async {
        laramgr.shared.logmsg(line)
    }
}

/// Shared SpringBoard RemoteCall executor for the ported Cyanide Home helpers
/// and the Tweak Loader. One serial queue prevents overlapping remote calls.
enum CyanideHomeRuntime {
    private static var didBootstrap = false
    static let springBoardQueue = DispatchQueue(
        label: "com.roooot.lara.springboard-ops", qos: .userInitiated)

    static func bootstrap() {
        if didBootstrap { return }
        didBootstrap = true
        ch_set_log_callback(chLogTrampoline)
    }

    @discardableResult
    static func bind(_ mgr: laramgr) -> Bool {
        bootstrap()
        guard mgr.rcready, let proc = mgr.sbProc, !proc.isBroken else {
            return false
        }
        ch_remote_set_session(proc)
        return true
    }


    /// Runs one live-tweak tick on the serial SpringBoard queue. Returns nil
    /// when no session is available or a lifecycle drain is in progress, so a
    /// ticker can keep waiting instead of treating that as a tweak failure.
    static func runLiveTick(_ mgr: laramgr, work: @escaping (RemoteCall) -> Bool) -> Bool? {
        bootstrap()
        guard mgr.rcready, let proc = mgr.sbProc, !proc.isBroken else { return nil }
        guard ch_remote_begin_operation() else { return nil }
        defer { ch_remote_end_operation() }
        guard mgr.rcready, mgr.sbProc === proc, !proc.isBroken else { return nil }
        ch_remote_set_session(proc)
        let ok = work(proc)
        return ok && !proc.isBroken
    }

    static func runSpringBoardWithSession(_ mgr: laramgr, name: String,
                                          work: @escaping (RemoteCall) -> Bool,
                                          completion: @escaping (Bool) -> Void) {
        bootstrap()
        guard mgr.rcready, let proc = mgr.sbProc else {
            Alertinator.shared.alert(
                title: "RemoteCall Not Ready",
                body: "Initialize RemoteCall on SpringBoard first (Applying tab).")
            completion(false)
            return
        }
        if proc.isBroken {
            let reason = proc.lastError ?? "SpringBoard RemoteCall session is broken; respring or reinitialize."
            mgr.rcLastError = reason
            mgr.logmsg("(ch) \(name) blocked: \(reason)")
            completion(false)
            return
        }
        mgr.logmsg("(ch) \(name)...")
        springBoardQueue.async {
            guard mgr.rcready, let current = mgr.sbProc,
                  current === proc, !proc.isBroken else {
                DispatchQueue.main.async {
                    mgr.logmsg("(ch) \(name) -> skipped (stale or broken session)")
                    completion(false)
                }
                return
            }
            guard ch_remote_begin_operation() else {
                DispatchQueue.main.async {
                    mgr.logmsg("(ch) \(name) -> skipped (session draining)")
                    completion(false)
                }
                return
            }
            defer { ch_remote_end_operation() }
            guard mgr.rcready, mgr.sbProc === proc, !proc.isBroken else {
                DispatchQueue.main.async {
                    mgr.logmsg("(ch) \(name) -> skipped (stale or broken session)")
                    completion(false)
                }
                return
            }
            ch_remote_set_session(proc)
            laraDiskDiag.log("\(name) start")
            let previousMode = ch_r_settle_get_mode()
            if previousMode != 2 { ch_r_settle_set_mode(2) }
            name.withCString { ch_r_perf_begin($0) }
            let workOK = work(proc)
            name.withCString { ch_r_perf_end($0) }
            if previousMode != 2 { ch_r_settle_set_mode(previousMode) }
            laraDiskDiag.log("\(name) end workOK=\(workOK) broken=\(proc.isBroken)")
            let broken = proc.isBroken
            let err = broken ? proc.lastError : nil
            let ok = workOK && !broken
            DispatchQueue.main.async {
                mgr.rcLastError = (err?.isEmpty == false) ? err : nil
                // The operation ran to completion against the captured live
                // session. If the app went to background while it was running,
                // the session is being torn down after this operation drains;
                // report the real result instead of failing it as "stale".
                if ok {
                    mgr.logmsg("(ch) \(name) -> ok")
                    completion(true)
                    return
                }
                guard mgr.rcready, mgr.sbProc === proc else {
                    mgr.logmsg("(ch) \(name) -> stale (session changed)")
                    completion(false)
                    return
                }
                if let err, !err.isEmpty {
                    mgr.logmsg("(ch) \(name) -> failed: \(err)")
                } else {
                    mgr.logmsg("(ch) \(name) -> failed")
                }
                completion(false)
            }
        }
    }
}
