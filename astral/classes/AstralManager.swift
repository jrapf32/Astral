//
//  laramgr.swift
//  lara
//
//  Created by ruter on 23.03.26.
//

import Combine
import CoreMotion
import Foundation
import Darwin
import notify
import UIKit
import WebKit

private func loadMutablePropertyListDictionary(from url: URL) throws -> NSMutableDictionary {
    let data = try Data(contentsOf: url)
    var format = PropertyListSerialization.PropertyListFormat.binary
    let plist = try PropertyListSerialization.propertyList(
        from: data,
        options: [.mutableContainersAndLeaves],
        format: &format
    )
    guard let dict = plist as? NSMutableDictionary else {
        throw "Property list root is not a dictionary."
    }
    return dict
}

private func clearImmutableForOverwriteIfNeeded(path: String) -> String? {
    let majorVersion = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
    guard majorVersion == 16 else { return nil }

    let fm = FileManager.default
    guard let attributes = try? fm.attributesOfItem(atPath: path) else { return nil }

    var updates: [FileAttributeKey: Any] = [:]
    if (attributes[.immutable] as? NSNumber)?.boolValue == true {
        updates[.immutable] = false
    }
    if (attributes[.appendOnly] as? NSNumber)?.boolValue == true {
        updates[.appendOnly] = false
    }
    guard !updates.isEmpty else { return nil }

    do {
        try fm.setAttributes(updates, ofItemAtPath: path)
        return nil
    } catch {
        return "clear immutable failed: \(error.localizedDescription)"
    }
}

final class laramgr: ObservableObject {
    @Published var log: String = ""
    @Published var hasOffsets: Bool = false
    @Published var dsrunning: Bool = false
    @Published var dsready: Bool = false
    @Published var dsattempted: Bool = false
    @Published var dsfailed: Bool = false
    @Published var dsprogress: Double = 0.0
    @Published var kernbase: UInt64 = 0
    @Published var kernslide: UInt64 = 0
    
    @Published var kaccessready: Bool = false
    @Published var kaccesserror: String?
    @Published var fileopinprogress: Bool = false
    @Published var testresult: String?
    #if !DISABLE_REMOTECALL
    @Published var rcrunning: Bool = false
    @Published var eligibilitystate: Bool?
    @Published var eu1progress: Double = 0.0
    @Published var eu1running: Bool = false
    @Published var eu2progress: Double = 0.0
    @Published var eu2running: Bool = false
    @Published var rcLastError: String?
    #endif
    
    @Published var vfsready: Bool = false
    @Published var vfsinitlog: String = ""
    @Published var vfsattempted: Bool = false
    @Published var vfsfailed: Bool = false
    @Published var vfsrunning: Bool = false
    @Published var vfsprogress: Double = 0.0
    @Published var sbxready: Bool = false
    @Published var sbxattempted: Bool = false
    @Published var sbxfailed: Bool = false
    @Published var sbxrunning: Bool = false
    @Published var rcready: Bool = false
    @Published var rcfailed: Bool = false
    @Published var showrespring: Bool = false
    
    @Published var showLogs: Bool = false
    private let cleanupQueue = DispatchQueue(label: "com.roooot.lara.cleanup")
    private var lifecycleTeardownInFlight = false
    private var autoReinitAfterBackground = false
    private var sceneIsActive = true
    private var respringRecoveryQueue = DispatchQueue(label: "com.roooot.lara.respring-recovery")
    private var respringRecoveryTimer: DispatchSourceTimer?
    private var respringWatchPid: pid_t = 0
    private var respringSawSpringBoardGone = false
    private var respringRecoveryInFlight = false
    private var respringRecoveryCount = 0
    private var respringRecoveryLastTime: TimeInterval = 0
    private var autoReapplyAudioStarted = false
    private var krwSuspended = false
    private var krwSuspendInFlight = false
    private var krwResumeInFlight = false
    private var backgroundSuspendPending = false
    private var pendingBackgroundCompletion: (() -> Void)?
    private let gravityMotionManager = CMMotionManager()
    private var gravityMotionAngle: Double?
    private var gravityMotionRunning = false
    private let gravityKeepAliveQueue = DispatchQueue(label: "com.roooot.lara.gravity-keepalive")
    private var gravityKeepAliveTimer: DispatchSourceTimer?
    private var gravityKeepAliveActive = false
    private var gravityKeepAliveCompletion: (() -> Void)?
    private var customTweakBackgroundActivityCount = 0
    var sceneTransitioning: Bool { lifecycleTeardownInFlight }
    
    var sbProc: RemoteCall?
    var ytProc = RemoteCall(process: "youtube", useMigFilterBypass: false)
    
    static let shared = laramgr()
    static let fontpath = "/System/Library/Fonts/Core/SFUI.ttf"
    static let italicfontpath = "/System/Library/Fonts/Core/SFUIItalic.ttf"
    static let monofontpath = "/System/Library/Fonts/Core/SFUIMono.ttf"
    init() {}

    struct AppInfo {
        let executable: String
        let displayName: String
        let bundleName: String
        let dataFolder: String
        let bundleFolder: String
    }
    
    func run(completion: ((Bool) -> Void)? = nil) {
        guard !dsrunning else { return }
        dsrunning = true
        dsready = false
        dsfailed = false
        dsattempted = true
        dsprogress = 0.0
        log = ""
        
        ds_set_log_callback { messageCStr in
            guard let messageCStr else { return }
            let message = String(cString: messageCStr)
            DispatchQueue.main.async {
                laramgr.shared.logmsg("(ds) \(message)")
            }
        }
        ds_set_progress_callback { progress in
            DispatchQueue.main.async {
                laramgr.shared.dsprogress = progress
            }
        }
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = ds_run()
            
            DispatchQueue.main.async {
                guard let self else { return }
                self.dsrunning = false
                let success = result == 0 && ds_is_ready()
                if success {
                    self.dsready = true
                    self.dsfailed = false
                    if !self.hasOffsets && offsets_ready() {
                        self.hasOffsets = true
                    }
                    self.kernbase = ds_get_kernel_base()
                    self.kernslide = ds_get_kernel_slide()
                    self.logmsg("\n(ds) exploit success!")
                    if ds_is_terminus_active() {
                        self.logmsg("(terminus) ANE kernel memory backend active")
                        globallogger.log("(terminus) ANE kernel memory backend active")
                    }
                    self.logmsg(String(format: "(ds) kernel_base:  0x%llx", self.kernbase))
                    self.logmsg(String(format: "(ds) kernel_slide: 0x%llx\n", self.kernslide))
                    globallogger.log("(ds) exploit success!")
                    globallogger.log(String(format: "(ds) kernel_base:  0x%llx", self.kernbase))
                    globallogger.log(String(format: "(ds) kernel_slide: 0x%llx", self.kernslide))
                    globallogger.divider()
                } else {
                    self.dsfailed = true
                    self.logmsg("\nexploit failed.\n")
                    globallogger.log("exploit failed.")
                    globallogger.divider()
                }
                self.dsprogress = 1.0
                completion?(success)
            }
        }
    }
    
    func logmsg(_ message: String) {
        DispatchQueue.main.async {
            self.log += message + "\n"
            globallogger.log(message)
        }
    }
    
    func kread64(address: UInt64) -> UInt64 {
        guard dsready else { return 0 }
        return ds_kread64(address)
    }
    
    func kwrite64(address: UInt64, value: UInt64) {
        guard dsready else { return }
        ds_kwrite64(address, value)
    }
    
    func kread32(address: UInt64) -> UInt32 {
        guard dsready else { return 0 }
        return ds_kread32(address)
    }
    
    func kwrite32(address: UInt64, value: UInt32) {
        guard dsready else { return }
        ds_kwrite32(address, value)
    }
    
    func panic() {
        guard dsready else { return }
        
        globallogger.log("triggering panic")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            let kernbase = ds_get_kernel_base()
            globallogger.log("writing to read-only memory at kernel base")
            ds_kwrite64(kernbase, 0xDEADBEEF)
        }
    }
    
    func respring() {
        showrespring = true
    }
    
    func vfsinit(completion: ((Bool) -> Void)? = nil) {
        guard dsready, hasOffsets, !vfsrunning else { return }
        vfs_setlogcallback(laramgr.vfslogcallback)
        vfs_setprogresscallback { progress in
            DispatchQueue.main.async {
                laramgr.shared.vfsprogress = progress
            }
        }
        vfsattempted = true
        vfsfailed = false
        vfsrunning = true
        vfsprogress = 0.0
        laraDiskDiag.log("vfsinit start")
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r = vfs_init()
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.vfsready = (r == 0 && vfs_isready())
                laraDiskDiag.log("vfsinit end ok=\(self.vfsready)")
                if self.vfsready {
                    self.vfsfailed = false
                    self.logmsg("\nvfs ready!\n")
                } else {
                    self.vfsfailed = true
                    self.logmsg("\nvfs init failed.\n")
                }
                self.vfsrunning = false
                self.vfsprogress = 1.0
                completion?(self.vfsready)
            }
        }
    }
    
    func sbxescape(completion: ((Bool) -> Void)? = nil) {
        guard dsready, hasOffsets, !sbxrunning else { return }
        sbxattempted = true
        sbxfailed = false
        sbxrunning = true
        laraDiskDiag.log("sbxescape start")
        
        sbx_setlogcallback(laramgr.sbxlogcallback)
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let r = sbx_escape(ds_get_our_proc())
            DispatchQueue.main.async {
                guard let self else { return }
                self.sbxready = (r == 0)
                laraDiskDiag.log("sbxescape end ok=\(self.sbxready)")
                if self.sbxready {
                    DispatchQueue.global(qos: .utility).async { [weak self] in
                        let result = laraANECacheCleaner.wipeAll(reason: "sbxescape")
                        let mb = ByteCountFormatter.string(
                            fromByteCount: result.bytes, countStyle: .file)
                        let err = result.errors.isEmpty ? "" :
                            " errors=\(result.errors.joined(separator: " | "))"
                        let notes = result.notes.isEmpty ? "" :
                            " notes=\(result.notes.joined(separator: " | "))"
                        DispatchQueue.main.async {
                            self?.logmsg("(disk) ane-cache wipeAll: removed=\(result.removed) freed=\(mb)\(err)\(notes)")
                            laraDiskDiag.log("ane-cache wipeAll")
                        }
                    }
                }
                if self.sbxready {
                    self.sbxfailed = false
                    self.logmsg("\nsandbox escape ready!\n")
                } else {
                    self.sbxfailed = true
                    self.logmsg("\nsandbox escape failed.\n")
                }
                self.sbxrunning = false
                completion?(self.sbxready)
            }
        }
    }
    
    private static let sbxlogcallback: @convention(c) (UnsafePointer<CChar>?) -> Void = { msg in
        guard let msg = msg else { return }
        let s = String(cString: msg)
        DispatchQueue.main.async {
            laramgr.shared.logmsg("(sbx) " + s)
        }
    }
    
    private static let vfslogcallback: @convention(c) (UnsafePointer<CChar>?) -> Void = { msg in
        guard let msg = msg else { return }
        let s = String(cString: msg)
        DispatchQueue.main.async {
            laramgr.shared.vfsinitlog += "(vfs) " + s + "\n"
            laramgr.shared.logmsg("(vfs) " + s)
        }
    }
    
    func vfslistdir(path: String, quiet: Bool = false) -> [(name: String, isDir: Bool)]? {
        guard vfsready else {
            if !quiet { logmsg(" listdir: not ready (\(path))") }
            return nil
        }
        var ptr: UnsafeMutablePointer<vfs_entry_t>?
        var count: Int32 = 0
        let r = vfs_listdir(path, &ptr, &count)
        guard r == 0, let entries = ptr else {
            if !quiet { logmsg(" listdir failed (\(path)) r=\(r)") }
            return nil
        }
        defer { vfs_freelisting(entries) }
        
        var items: [(String, Bool)] = []
        for i in 0..<Int(count) {
            let e = entries[i]
            let name = withUnsafePointer(to: e.name) { p in
                p.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
            }
            items.append((name, e.d_type == 4))
        }
        if !quiet { logmsg(" listdir \(path) -> \(items.count)") }
        return items.sorted { $0.0.lowercased() < $1.0.lowercased() }
    }
    
    func vfsread(path: String, maxSize: Int = 512 * 1024) -> Data? {
        guard vfsready else { return nil }
        let fsz = vfs_filesize(path)
        if fsz <= 0 { return nil }
        let toRead = min(Int(fsz), maxSize)
        var buf = [UInt8](repeating: 0, count: toRead)
        let n = vfs_read(path, &buf, toRead, 0)
        if n <= 0 { return nil }
        return Data(buf.prefix(Int(n)))
    }
    
    func vfswrite(path: String, data: Data) -> Bool {
        guard vfsready else { return false }
        return data.withUnsafeBytes { ptr in
            let n = vfs_write(path, ptr.baseAddress, data.count, 0)
            return n > 0
        }
    }
    
    func vfssize(path: String) -> Int64 {
        guard vfsready else { return -1 }
        return vfs_filesize(path)
    }
    
    func vfsoverwritefromlocalpath(target: String, source: String) -> Bool {
        print("(vfs) target \(source) -> \(target)")
        
        guard vfsready else {
            print("(vfs) not ready")
            return false
        }
        
        guard FileManager.default.fileExists(atPath: source) else {
            print("(vfs) source file not found: \(source)")
            return false
        }
        
        let r = vfs_overwritefile(target, source)
        
        print("(vfs) vfs_overwritefile returned: \(r)")
        
        if r == 0 {
            print("(vfs) file overwritten")
        } else {
            print("(vfs) failed to overwrite file")
        }
        
        return r == 0
    }
    
    func vfsoverwritewithdata(target: String, data: Data) -> Bool {
        guard vfsready else { return false }
        let tmp = NSTemporaryDirectory() + "vfs_src_\(arc4random()).bin"
        do { try data.write(to: URL(fileURLWithPath: tmp)) } catch { return false }
        let ok = vfsoverwritefromlocalpath(target: target, source: tmp)
        try? FileManager.default.removeItem(atPath: tmp)
        return ok
    }
    
    private func sbxoverwrite(path: String, data: Data) -> (ok: Bool, message: String) {
        let immutableMessage = clearImmutableForOverwriteIfNeeded(path: path)
        let fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
        if fd == -1 {
            let prefix = immutableMessage.map { "\($0), " } ?? ""
            return (false, "\(prefix)sbx open failed: errno=\(errno) \(String(cString: strerror(errno)))")
        }
        defer { close(fd) }
        
        var total = 0
        let wroteAll = data.withUnsafeBytes { ptr -> Bool in
            guard let base = ptr.baseAddress else { return ptr.count == 0 }
            while total < ptr.count {
                let n = write(fd, base.advanced(by: total), ptr.count - total)
                if n <= 0 { return false }
                total += n
            }
            return true
        }
        
        if !wroteAll {
            return (false, "sbx write failed: errno=\(errno) \(String(cString: strerror(errno)))")
        }

        if ftruncate(fd, off_t(total)) != 0 {
            return (false, "sbx truncate failed: errno=\(errno) \(String(cString: strerror(errno)))")
        }
        
        return (true, "ok (\(total) bytes)")
    }
    
    @discardableResult
    func lara_overwritefile(target: String, source: String, fallback_vfs: Bool = true) -> (ok: Bool, message: String) {
        guard FileManager.default.fileExists(atPath: source) else {
            return (false, "source file not found: \(source)")
        }
        
        let result: (ok: Bool, message: String)
        if sbxready {
            do {
                let data = try Data(contentsOf: URL(fileURLWithPath: source))
                result = sbxoverwrite(path: target, data: data)
            } catch {
                result = (false, "sbx read source failed: \(error.localizedDescription)")
            }
        } else {
            result = (false, "sbx not ready")
        }
        
        if result.ok {
            return result
        }

        guard fallback_vfs else {
            return result
        }
        
        guard vfsready else {
            return (false, result.message + " | vfs not ready")
        }
        
        let ok = vfsoverwritefromlocalpath(target: target, source: source)
        return ok ? (true, "ok (vfs overwrite)") : (false, result.message + " | vfs overwrite failed")
    }
    
    @discardableResult
    func lara_overwritefile(target: String, data: Data, fallback_vfs: Bool = true) -> (ok: Bool, message: String) {
        let result = sbxready ? sbxoverwrite(path: target, data: data) : (false, "sbx not ready")
        if result.0 {
            return result
        }

        guard fallback_vfs else {
            return result
        }
        
        guard vfsready else {
            return (false, result.1 + ", vfs not ready")
        }
        
        let ok = vfsoverwritewithdata(target: target, data: data)
        return ok ? (true, "vfs overwrite ok") : (false, result.1 + ", vfs overwrite failed")
    }
    
    func vfszeropage(at path: String, dumb: Bool) -> Bool {
        if dumb {
            guard vfsready else {
                self.logmsg("(vfs) zerofile failed (vfs not ready)")
                return false
            }
    
            let ok = path.withCString { vfs_zerofile($0) } == 0

            if !ok {
                self.logmsg("(vfs) zerofile failed")
                return false
            }
            
            self.logmsg("(vfs) zeroed \(path)")
            return true
        } else {
            let result = path.withCString { cpath in
                vfs_zeropage(cpath, 0)
            }

            if result != 0 {
                self.logmsg("(vfs) zeropage failed")
                return false
            }
    
            self.logmsg("(vfs) zeroed first page of \(path)")
            return true
        }
    }
    
    func sbxgettoken(pid: Int32) -> UInt64? {
        let addr = sbx_gettoken(pid)

        guard addr != 0 else {
            return nil
        }

        return addr
    }

    func sbxgettokenstring(pid: Int32) -> String? {
        guard let cstr = sbx_copytoken(pid) else {
            return nil
        }
        defer { sbx_freestr(cstr) }
        return String(cString: cstr)
    }

    func sbxissuetoken(extClass: String, path: String) -> String? {
        guard let cstr = sbx_issue_token(extClass, path) else {
            return nil
        }
        defer { sbx_freestr(cstr) }
        return String(cString: cstr)
    }
    
    func sbxelevate() {
        DispatchQueue.main.async {
            sbx_elevate();
        }
    }
    
    func isapfs(_ path: String) -> Bool {
        var s = statfs()
        guard path.withCString({ statfs($0, &s) }) == 0 else {
            return false
        }
        
        let fstypename = s.f_fstypename
        return withUnsafePointer(to: fstypename) { ptr in
            ptr.withMemoryRebound(to: CChar.self, capacity: MemoryLayout.size(ofValue: fstypename)) {
                String(cString: $0) == "apfs"
            }
        }
    }

    // inspired by nugget from leminlimez
    func PPHelper() -> Bool {
        do {
            let fm = FileManager.default
            let dataFolder = "/private/var/mobile/Containers/Data/Application"
            let bundleFolder = "/private/var/containers/Bundle/Application"
            var bundleIDs = ["com.apple.PosterBoard"]
            if UIDevice.current.userInterfaceIdiom == .phone {
                bundleIDs.append("com.apple.CarPlayWallpaper")
            }
            guard let appList = getAppList() else { return false}
            var hashes: [String:String] = [:]
            for bundleID in bundleIDs {
                if let appInfo = appList[bundleID] {
                    hashes[bundleID] = appInfo.dataFolder
                } else {
                    // this shouldn't happen
                    logmsg("Could not find app with bundle ID \(bundleID).")
                    return false
                }
            }
            var PPbundleID = "com.leemin.Pocket-Poster"
            for (bundleID, info) in appList {
                if info.executable == "Pocket Poster" {
                    PPbundleID = bundleID
                    break
                } else if info.executable == "LiveContainer" {
                    PPbundleID = bundleID
                }
            }
            if let PPHash = appList[PPbundleID]?.dataFolder {
                for bundleID in hashes.keys {
                    let fileName = "Nugget" + bundleID.replacingOccurrences(of: "com.apple.", with: "") + "Hash"
                    let content = hashes[bundleID]!
                    let filePath = dataFolder + "/" + PPHash + "/Documents/" + fileName
                    try content.write(to: URL(fileURLWithPath: filePath), atomically: true, encoding: .utf8)
                    logmsg("Wrote hash \(content) to \(filePath)")
                }
                return true
            } else {
                logmsg("Please install Pocket Poster before using Pocket Poster Helper. If you do have Pocket Poster installed, make sure you did not modify the bundle ID. If you installed Pocket Poster inside of LiveContainer, make sure you also did not modify the bundle ID of LiveContainer.")
                return false
            }
        } catch {
            logmsg("Error with Pocket Poster Helper: \(error.localizedDescription)")
            return false
        }
    }

    func getAppList() -> [String:AppInfo]? {
        let fm = FileManager.default
        let dataFolder = "/private/var/mobile/Containers/Data/Application"
        let bundleFolder = "/private/var/containers/Bundle/Application"
        var appList: [String:AppInfo] = [:]
        do {
            let appData = try fm.contentsOfDirectory(atPath: dataFolder)
            for app in appData {
                if let plist = NSDictionary(contentsOf: URL(fileURLWithPath: dataFolder + "/" + app + "/.com.apple.mobile_container_manager.metadata.plist")),
                    let bundleID = plist["MCMMetadataIdentifier"] as? String {
                    appList[bundleID] = AppInfo(executable: "", displayName: "", bundleName: "", dataFolder: app, bundleFolder: "")
                }
            }

            let appBundles = try fm.contentsOfDirectory(atPath: bundleFolder)
            for app in appBundles {
                let appPath = bundleFolder + "/" + app
                let contents = try fm.contentsOfDirectory(atPath: appPath)
                for item in contents {
                    if item.hasSuffix(".app") {
                        if let plist = NSDictionary(contentsOf: URL(fileURLWithPath: appPath + "/" + item + "/Info.plist")),
                            let bundleID = plist["CFBundleIdentifier"] as? String {
                            let executable = plist["CFBundleExecutable"] as? String ?? ""
                            let displayName = plist["CFBundleDisplayName"] as? String ?? ""
                            let bundleName = plist["CFBundleName"] as? String ?? ""
                            let dataFolderID = appList[bundleID]?.dataFolder ?? ""
                            let appInfo = AppInfo(executable: executable, displayName: displayName, bundleName: bundleName, dataFolder: dataFolderID, bundleFolder: app)
                            appList[bundleID] = appInfo
                        }
                        break
                    }
                }

            }
        } catch {
            logmsg("Error getting app list: \(error.localizedDescription)")
            return nil
        }
        return appList
    }
    
    func setplistvalue(path: String, key: (key: String, value: Any?), force: Bool = false) -> (ok: Bool, message: String) {
        do {
            let fm = FileManager.default
            var dict = NSMutableDictionary()
            if !fm.fileExists(atPath: path) {
                if !force { return (false, "file at \(path) does not exist or couldn't be found") }
            } else {
                dict = try loadMutablePropertyListDictionary(from: URL(fileURLWithPath: path))
            }
            if let value = key.value {
                dict[key.key] = value
            } else {
                dict.removeObject(forKey: key.key)
            }
            let data = try PropertyListSerialization.data(
                fromPropertyList: dict,
                format: .binary,
                options: 0
            )
            let result = self.lara_overwritefile(
                target: path,
                data: data
            )
            if result.ok {
                return (true, "overwrote plist at path \(path)")
            } else {
                return(false, "overwrite failed: \(result.message)")
            }
        } catch {
            return (false, "an error occurred: \(error)")
        }
    }

    func getplistvalue(path: String, key: String) -> (ok: Bool, message: String, value: Any?) {
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: path) {
                let dict = try loadMutablePropertyListDictionary(from: URL(fileURLWithPath: path))
                if let value = dict[key] {
                    return (true, "success", value)
                } else {
                    return (false, "key \(key) not found", nil)
                }
            } else {
                return (false, "file at \(path) does not exist or couldn't be found", nil)
            }
        } catch {
            return (false, "an error occurred: \(error)", nil)
        }
    }

    @discardableResult
    func apfsown(path: String, uid: UInt32, gid: UInt32) -> Bool {
        if !isapfs(path) {
            print("\(path) is apfs!")
        }
        
        let result = path.withCString { cPath in
            apfs_own(cPath, uid_t(uid), gid_t(gid))
        }
        
        if result != 0 {
            print("failed to chown \(path)")
            return false
        }
        
        print("changed owner of \(path) to \(uid):\(gid)!")
        return true
    }
    
    #if !DISABLE_REMOTECALL
    func rcinit(process: String, migbypass: Bool = false, allowBackground: Bool = false, completion: ((Bool) -> Void)? = nil) {
        guard dsready, !rcready, !rcrunning, !lifecycleTeardownInFlight else {
            completion?(false)
            return
        }
        
        rcrunning = true
        rcfailed = false
        rcLastError = nil
        logmsg("initializing remote call on \(process)...")
        laraDiskDiag.log("rcinit \(process) start")
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let proc = RemoteCall(process: process, useMigFilterBypass: migbypass)
            
            DispatchQueue.main.async {
                guard let self = self else {
                    proc?.destroy()
                    completion?(false)
                    return
                }
                if self.lifecycleTeardownInFlight ||
                    (!self.sceneIsActive && !allowBackground) ||
                    self.krwSuspended || self.krwSuspendInFlight {
                    self.rcrunning = false
                    laraDiskDiag.log("rcinit \(process) cancelled")
                    self.autoReinitAfterBackground = true
                    if let proc {
                        self.cleanupQueue.async { proc.destroy() }
                    }
                    if self.sceneIsActive && self.backgroundSuspendPending {
                        self.backgroundSuspendPending = false
                        let done = self.pendingBackgroundCompletion
                        self.pendingBackgroundCompletion = nil
                        done?()
                        self.handleSceneBecameActive()
                    } else {
                        self.completePendingBackgroundCleanup()
                    }
                    DispatchQueue.main.async { completion?(false) }
                    return
                }
                if self.backgroundSuspendPending {
                    // Background happened while RemoteCall was initialising;
                    // suspend was deferred so its TRO thread stays valid. If
                    // we are active again, keep this freshly built session.
                    self.backgroundSuspendPending = false
                    let done = self.pendingBackgroundCompletion
                    self.pendingBackgroundCompletion = nil
                    self.autoReinitAfterBackground = false
                    done?()
                }
                self.sbProc = proc
                let success = proc != nil
                laraDiskDiag.log("rcinit \(process) end ok=\(success)")
                if success, let proc {
                    DispatchQueue.global(qos: .utility).async { [weak self] in
                        Thread.sleep(forTimeInterval: 3.0)
                        let result = laraANECacheCleaner.wipeAll(reason: "rcinit")
                        let mb = ByteCountFormatter.string(
                            fromByteCount: result.bytes, countStyle: .file)
                        let err = result.errors.isEmpty ? "" :
                            " errors=\(result.errors.joined(separator: " | "))"
                        let notes = result.notes.isEmpty ? "" :
                            " notes=\(result.notes.joined(separator: " | "))"
                        DispatchQueue.main.async {
                            self?.logmsg("(disk) ane-cache rcinit wipeAll: removed=\(result.removed) freed=\(mb)\(err)\(notes)")
                            laraDiskDiag.log("ane-cache rcinit wipeAll")
                        }
                    }
                    self.logmsg("remote call initialized on \(process)")
                    self.rcLastError = nil
                    // Bind the shared Cyanide Home/Tweak Loader session and
                    // reopen the whole-operation admission gate.
                    cy_resume_external_proc()
                    ch_remote_set_session(proc)
                    self.rcrunning = false
                    self.rcready = true
                    self.autoReinitAfterBackground = false
                    self.startRespringRecoveryMonitorIfNeeded()
                } else {
                    let error = RemoteCall.lastInitError()
                    self.rcLastError = error
                    if let error, !error.isEmpty {
                        self.logmsg("remote call init failed on \(process): \(error)")
                    } else {
                        self.logmsg("remote call init failed on \(process)")
                    }
                    self.rcrunning = false
                    self.completePendingBackgroundCleanup()
                }
                completion?(success)
                if success {
                    LaraTweakAutoApply.schedule(manager: self)
                }
            }
        }
    }
    
    func rcinitDaemon(serviceName: String, framework: String? = nil, process: String, migbypass: Bool = false, completion: ((RemoteCall?) -> Void)? = nil) {
        guard dsready, let sbProc else {
            completion?(nil)
            return
        }
        
        rcrunning = true
        logmsg("initializing remote call on \(process)...")
        
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            if process.withCString({ proc_find_by_name($0) == 0 }) {
                wake_up_daemon(sbProc, serviceName, framework)
                sleep(1) // give the daemon some time to start up
            }
            
            let proc = RemoteCall(process: process, useMigFilterBypass: migbypass)
            completion?(proc)
            
            DispatchQueue.main.async {
                guard let self = self else { return }
                let success = proc != nil
                if success {
                    self.logmsg("remote call initialized on \(process)")
                    self.rcrunning = false
                } else {
                    let error = RemoteCall.lastInitError()
                    if let error, !error.isEmpty {
                        self.logmsg("remote call init failed on \(process): \(error)")
                    } else {
                        self.logmsg("remote call init failed on \(process)")
                    }
                    self.rcrunning = false
                }
            }
        }
    }
    
    func rcdestroy(completion: (() -> Void)? = nil) {
        guard rcready || sbProc != nil || ytProc != nil else {
            completion?()
            return
        }
        
        logmsg("destroying remote call session...")
        if lifecycleTeardownInFlight {
            completion?()
            return
        }
        stopRespringRecoveryMonitor()
        stopAutoReapplyAudioIfNeeded()
        lifecycleTeardownInFlight = true
        ch_remote_begin_drain()
        rcready = false
        let proc = sbProc
        let yt = ytProc
        sbProc = nil
        ytProc = nil
        
        cleanupQueue.async { [weak self] in
            // Let an in-flight Tweak Loader/Home operation finish using the
            // live session before the thread state and exception ports go.
            ch_remote_wait_drain()
            let preserveTheme = (proc != nil && !proc!.isBroken && proc!.isTargetAlive)
            cy_clear_external_proc_preserving_theme(preserveTheme)
            proc?.destroy()
            yt?.destroy()
            
            DispatchQueue.main.async {
                guard let self else {
                    completion?()
                    return
                }
                self.lifecycleTeardownInFlight = false
                self.logmsg("remote call session destroyed")
                completion?()
                if self.autoReinitAfterBackground && self.sceneIsActive &&
                    !self.krwSuspendInFlight && !self.krwSuspended &&
                    self.dsready && !self.rcready && !self.rcrunning {
                    self.autoReinitAfterBackground = false
                    self.logmsg("reinitializing RemoteCall after foreground")
                    self.rcinit(process: "SpringBoard", migbypass: false)
                }
            }
        }
    }

    private func interfaceOrientationForGravity() -> UIInterfaceOrientation {
        for scene in UIApplication.shared.connectedScenes {
            if let ws = scene as? UIWindowScene {
                return ws.interfaceOrientation
            }
        }
        return .portrait
    }

    private func gravityAngle(from motion: CMDeviceMotion?) -> Double? {
        guard let g = motion?.gravity else { return nil }
        let dx: Double
        let dy: Double
        // CoreMotion reports gravity in device hardware axes (portrait right /
        // top). Rotate it into the current interface axes so portrait,
        // landscape and upside-down all fall toward the floor.
        switch interfaceOrientationForGravity() {
        case .landscapeLeft:
            // UIInterfaceOrientation.landscapeLeft has the home button on the
            // left (UIDeviceOrientation.landscapeRight): screen down = device +X.
            dx = g.y; dy = g.x
        case .landscapeRight:
            // Home button on the right: screen down = device -X.
            dx = -g.y; dy = -g.x
        case .portraitUpsideDown:
            dx = -g.x; dy = g.y
        default:
            dx = g.x; dy = -g.y
        }
        guard hypot(dx, dy) > 0.2 else { return nil }
        return atan2(dy, dx)
    }

    private func updateGravityMotionAngle(_ motion: CMDeviceMotion?) {
        if let angle = gravityAngle(from: motion) {
            gravityMotionAngle = angle
        }
    }

    private func releaseGravityPhysicsIfNeeded() -> Bool {
        guard rcready else { return false }
        _ = ch_gravity_motion_start()
        updateGravityMotionAngle(gravityMotionManager.deviceMotion)
        if let motionAngle = gravityMotionAngle {
            _ = ch_gravity_set_accelerometer_angle(motionAngle)
        }
        return ch_gravity_start_pending()
    }

    private func beginGravityLiveKeepAlive() -> Bool {
        guard rcready else { return false }
        if gravityKeepAliveActive {
            startLiveAudioKeepAlive()
            return true
        }
        _ = ch_gravity_motion_start()
        gravityKeepAliveActive = true
        let timer = DispatchSource.makeTimerSource(queue: gravityKeepAliveQueue)
        timer.schedule(deadline: .now() + 0.05, repeating: 0.05)
        timer.setEventHandler { [weak self] in
            guard let self, self.gravityKeepAliveActive else { return }
            _ = ch_gravity_poll_motion()
        }
        gravityKeepAliveTimer = timer
        timer.resume()
        startLiveAudioKeepAlive()
        logmsg("(gravity) live accelerometer steering active")
        return true
    }

    // Stop background accelerometer polling when Lara returns to the
    // foreground. The RemoteCall session intentionally stays alive while
    // Gravity is active and is torn down normally once Gravity is disabled.
    private func endGravityKeepAlive() {
        guard gravityKeepAliveActive else { return }
        gravityKeepAliveActive = false
        gravityKeepAliveTimer?.cancel()
        gravityKeepAliveTimer = nil
        // Let an in-flight poll tick finish before stopping remote motion.
        gravityKeepAliveQueue.sync {}
        if rcready {
            ch_gravity_stop_motion()
        }
        stopLiveAudioKeepAlive()
        logmsg("(gravity) live accelerometer steering paused")
    }

    func startGravityMotionUpdates() {
        guard gravityMotionManager.isDeviceMotionAvailable else { return }
        if !gravityMotionRunning {
            gravityMotionRunning = true
            gravityMotionManager.deviceMotionUpdateInterval = 0.05
            // CoreMotion delivers on the main queue so reading the active
            // UIWindowScene orientation and updating gravityMotionAngle stays
            // on the main thread.
            gravityMotionManager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                self?.updateGravityMotionAngle(motion)
            }
        }
        // Make sure a sample is available even if Apply and Background happen back-to-back.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, self.gravityMotionAngle == nil else { return }
            self.updateGravityMotionAngle(self.gravityMotionManager.deviceMotion)
        }
    }

    func stopGravityMotionUpdates() {
        guard gravityMotionRunning else { return }
        gravityMotionRunning = false
        gravityMotionAngle = nil
        gravityMotionManager.stopDeviceMotionUpdates()
    }

    /// Keeps SpringBoard RemoteCall and KRW alive while a custom tweak's live
    /// ticker is active in the background. Uses the same silent-audio
    /// background mode as Gravity's live accelerometer steering.
    func beginCustomTweakBackgroundActivity() {
        customTweakBackgroundActivityCount += 1
    }

    func endCustomTweakBackgroundActivity() {
        customTweakBackgroundActivityCount = max(0, customTweakBackgroundActivityCount - 1)
        guard customTweakBackgroundActivityCount == 0,
              !sceneIsActive, !gravityKeepAliveActive else { return }
        stopLiveAudioKeepAlive()
        if rcready || sbProc != nil {
            handleBackgrounded()
        }
    }

    private func performBackgroundSuspend(completion: (() -> Void)?) {
        guard dsready, !krwSuspended, !krwSuspendInFlight else {
            completion?()
            return
        }
        krwSuspendInFlight = true
        cleanupQueue.async {
            // Restore the app-backed socket receive queue and close its
            // descriptors while the app is still running. Otherwise a
            // force-quit lets the kernel close the socket with the fake
            // queue still installed, panicking in sbflush().
            let status = ds_suspend_kernel_access()
            DispatchQueue.main.async {
                self.krwSuspendInFlight = false
                if status == 0 {
                    self.krwSuspended = true
                    self.logmsg("(krw) socket carrier suspended for background")
                } else {
                    self.logmsg("(krw) suspend failed status=\(status)")
                }
                completion?()
                if self.sceneIsActive {
                    self.handleSceneBecameActive()
                }
            }
        }
    }

    private func completePendingBackgroundCleanup() {
        guard backgroundSuspendPending else { return }
        backgroundSuspendPending = false
        let done = pendingBackgroundCompletion
        pendingBackgroundCompletion = nil
        if sceneIsActive {
            autoReinitAfterBackground = false
            done?()
            return
        }
        performBackgroundSuspend(completion: done)
    }

    private var autoReapplyAfterRespringEnabled: Bool {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "autoReapplyAfterRespring") == nil {
            return true
        }
        return defaults.bool(forKey: "autoReapplyAfterRespring")
    }

    func autoReapplySettingChanged() {
        if autoReapplyAfterRespringEnabled {
            respringRecoveryCount = 0
            respringRecoveryLastTime = 0
            startRespringRecoveryMonitorIfNeeded()
            if !sceneIsActive && dsready && !krwSuspended &&
                (rcready || sbProc != nil) {
                startAutoReapplyAudioIfNeeded()
            }
        } else {
            stopRespringRecoveryMonitor()
            stopAutoReapplyAudioIfNeeded()
        }
    }

    private func startAutoReapplyAudioIfNeeded() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.startAutoReapplyAudioIfNeeded()
            }
            return
        }
        guard !autoReapplyAudioStarted else { return }
        autoReapplyAudioStarted = true
        startLiveAudioKeepAlive()
        logmsg("(respring) background keepalive audio active")
    }

    private func stopAutoReapplyAudioIfNeeded() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.stopAutoReapplyAudioIfNeeded()
            }
            return
        }
        guard autoReapplyAudioStarted else { return }
        autoReapplyAudioStarted = false
        if !gravityKeepAliveActive && customTweakBackgroundActivityCount == 0 {
            stopLiveAudioKeepAlive()
        }
    }

    private func startRespringRecoveryMonitorIfNeeded() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.startRespringRecoveryMonitorIfNeeded()
            }
            return
        }
        guard autoReapplyAfterRespringEnabled, dsready, !krwSuspended,
              !krwSuspendInFlight, let sb = sbProc, sb.pid > 0, !sb.isBroken else {
            return
        }
        if respringRecoveryTimer != nil && respringWatchPid == sb.pid {
            return
        }
        stopRespringRecoveryMonitor()
        respringWatchPid = sb.pid
        respringSawSpringBoardGone = false
        let timer = DispatchSource.makeTimerSource(queue: respringRecoveryQueue)
        timer.schedule(deadline: .now() + 1.0, repeating: 0.5)
        timer.setEventHandler { [weak self] in
            self?.pollSpringBoardForRespring()
        }
        respringRecoveryTimer = timer
        timer.resume()
        logmsg("(respring) monitor armed for SpringBoard pid \(sb.pid)")
    }

    private func stopRespringRecoveryMonitor() {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.stopRespringRecoveryMonitor()
            }
            return
        }
        respringRecoveryTimer?.cancel()
        respringRecoveryTimer = nil
        respringWatchPid = 0
        respringSawSpringBoardGone = false
    }

    private func pollSpringBoardForRespring() {
        let oldPid = respringWatchPid
        guard oldPid > 0, !respringRecoveryInFlight,
              autoReapplyAfterRespringEnabled, dsready,
              !krwSuspended, !krwSuspendInFlight else {
            return
        }
        errno = 0
        let alive = kill(oldPid, 0) == 0 || errno == EPERM
        if alive { return }
        guard errno == ESRCH else { return }
        if !respringSawSpringBoardGone {
            respringSawSpringBoardGone = true
            DispatchQueue.main.async { [weak self] in
                self?.logmsg("(respring) old SpringBoard pid \(oldPid) exited; waiting for respawn")
            }
        }
        let proc = "SpringBoard".withCString { proc_find_by_name($0) }
        guard proc != 0 else { return }
        let rawPid = ds_kread32(proc + UInt64(off_proc_p_pid))
        let newPid = pid_t(bitPattern: rawPid)
        guard newPid > 0, newPid != oldPid else { return }
        if respringRecoveryInFlight { return }
        respringRecoveryInFlight = true
        DispatchQueue.main.async { [weak self] in
            self?.handleDetectedSpringBoardRespawn(newPid: newPid)
        }
    }

    private func handleDetectedSpringBoardRespawn(newPid: pid_t) {
        guard autoReapplyAfterRespringEnabled, dsready,
              !krwSuspended, !krwSuspendInFlight else {
            respringRecoveryInFlight = false
            return
        }
        let now = Date().timeIntervalSinceReferenceDate
        if respringRecoveryLastTime > 0 &&
            now - respringRecoveryLastTime < 30.0 {
            respringRecoveryCount += 1
        } else {
            respringRecoveryCount = 1
        }
        respringRecoveryLastTime = now
        if respringRecoveryCount >= 2 {
            stopRespringRecoveryMonitor()
            stopAutoReapplyAudioIfNeeded()
            UserDefaults.standard.set(false, forKey: "autoReapplyAfterRespring")
            logmsg("(respring) repeated resprings detected; auto-reapply disabled")
            autoReinitAfterBackground = true
            lifecycleTeardownInFlight = true
            rcready = false
            rcrunning = false
            rcLastError = nil
            let old = sbProc
            sbProc = nil
            ch_remote_begin_drain()
            cleanupQueue.async { [weak self] in
                ch_remote_wait_drain()
                cy_clear_external_proc()
                old?.destroy()
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.lifecycleTeardownInFlight = false
                    self.respringRecoveryInFlight = false
                    if !self.sceneIsActive {
                        self.performBackgroundSuspend(completion: nil)
                    }
                }
            }
            return
        }

        stopRespringRecoveryMonitor()
        logmsg("(respring) SpringBoard respawned pid=\(newPid); reinitializing RemoteCall")
        lifecycleTeardownInFlight = true
        rcready = false
        rcrunning = false
        rcLastError = nil
        let old = sbProc
        sbProc = nil
        ch_remote_begin_drain()
        cleanupQueue.async { [weak self] in
            ch_remote_wait_drain()
            cy_clear_external_proc()
            old?.destroy()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.lifecycleTeardownInFlight = false
                self.respringRecoveryInFlight = false
                guard self.autoReapplyAfterRespringEnabled, self.dsready,
                      !self.krwSuspended else {
                    if !self.sceneIsActive {
                        self.performBackgroundSuspend(completion: nil)
                    }
                    return
                }
                self.rcinit(process: "SpringBoard", migbypass: false,
                            allowBackground: true) { success in
                    if success {
                        self.logmsg("(respring) RemoteCall ready after respring")
                    } else {
                        self.autoReinitAfterBackground = true
                        self.logmsg("(respring) RemoteCall reinit failed: \(self.rcLastError ?? "unknown")")
                    }
                }
            }
        }
    }

    func handleBackgrounded(completion: (() -> Void)? = nil) {
        sceneIsActive = false
        if gravityKeepAliveActive {
            completion?()
            return
        }
        let hadRemote = rcready || sbProc != nil || ytProc != nil
        // A RemoteCall setup in flight keeps reading through the socket
        // carrier. Tearing the carrier down underneath it leaves the newly
        // created TRO thread waiting forever (getpid timeout). Defer the
        // socket restore until setup finishes or is cancelled.
        if rcrunning && !krwSuspended {
            autoReinitAfterBackground = true
            backgroundSuspendPending = true
            pendingBackgroundCompletion = completion
            return
        }
        if hadRemote || rcrunning || krwSuspended {
            autoReinitAfterBackground = true
        }
        if krwSuspended || krwSuspendInFlight || !dsready {
            completion?()
            return
        }
        // Release any staged Gravity physics now, while RemoteCall is still
        // alive, so the drop is visible on the Home Screen instead of running
        // behind Lara's foreground window. If it started, keep the session
        // alive briefly so the background task can feed live accelerometer
        // tilt into SpringBoard while the icons are falling.
        let gravityStarted = releaseGravityPhysicsIfNeeded()
        let gravityLive = gravityStarted || ch_gravity_live_active()
        if gravityLive && hadRemote && dsready && !krwSuspended && !krwSuspendInFlight {
            autoReinitAfterBackground = false
            if beginGravityLiveKeepAlive() {
                // End the UIBackgroundTask; silent audio background mode keeps
                // the process alive for continuous accelerometer steering.
                completion?()
                return
            }
        }
        if customTweakBackgroundActivityCount > 0 && hadRemote &&
            dsready && !krwSuspended && !krwSuspendInFlight {
            autoReinitAfterBackground = false
            startLiveAudioKeepAlive()
            completion?()
            return
        }
        if autoReapplyAfterRespringEnabled && hadRemote && dsready &&
            !krwSuspended && !krwSuspendInFlight && !rcrunning {
            autoReinitAfterBackground = false
            startAutoReapplyAudioIfNeeded()
            startRespringRecoveryMonitorIfNeeded()
            completion?()
            return
        }

        let finishBackground = { [weak self] in
            guard let self else {
                completion?()
                return
            }
            guard self.dsready && !self.krwSuspended &&
                  !self.krwSuspendInFlight else {
                completion?()
                if self.sceneIsActive { self.handleSceneBecameActive() }
                return
            }
            self.performBackgroundSuspend(completion: completion)
        }

        if hadRemote {
            rcdestroy(completion: finishBackground)
        } else {
            finishBackground()
        }
    }

    private func resumeKernelAccessForForeground(completion: @escaping (Bool) -> Void) {
        guard krwSuspended, dsready else {
            completion(true)
            return
        }
        guard !krwResumeInFlight else {
            completion(false)
            return
        }
        krwResumeInFlight = true
        cleanupQueue.async {
            let status = ds_resume_kernel_access()
            if status != 0 {
                _ = ds_deinit()
            }
            DispatchQueue.main.async {
                self.krwResumeInFlight = false
                if status == 0 {
                    self.krwSuspended = false
                    self.logmsg("(krw) socket carrier resumed")
                    completion(true)
                } else {
                    self.krwSuspended = false
                    self.dsready = false
                    self.logmsg("(krw) resume failed status=\(status); run exploit again")
                    completion(false)
                }
            }
        }
    }

    func handleSceneBecameActive() {
        sceneIsActive = true
        if gravityKeepAliveActive {
            endGravityKeepAlive()
            autoReinitAfterBackground = false
        }
        if customTweakBackgroundActivityCount > 0 {
            autoReinitAfterBackground = false
            if !gravityKeepAliveActive { stopLiveAudioKeepAlive() }
        }
        if autoReapplyAudioStarted && !gravityKeepAliveActive &&
            customTweakBackgroundActivityCount == 0 {
            stopAutoReapplyAudioIfNeeded()
        }
        if lifecycleTeardownInFlight || krwSuspendInFlight {
            // Background cleanup completion will resume KRW and/or reinit.
            return
        }
        if krwSuspended {
            guard !krwResumeInFlight else { return }
            resumeKernelAccessForForeground { [weak self] ok in
                guard let self, ok else { return }
                if self.autoReinitAfterBackground && self.dsready &&
                    !self.rcready && !self.rcrunning {
                    self.autoReinitAfterBackground = false
                    self.logmsg("reinitializing RemoteCall after foreground")
                    self.rcinit(process: "SpringBoard", migbypass: false)
                } else if self.rcready {
                    self.autoReinitAfterBackground = false
                }
            }
            return
        }
        if autoReinitAfterBackground && dsready && !rcready && !rcrunning {
            autoReinitAfterBackground = false
            logmsg("reinitializing RemoteCall after foreground")
            rcinit(process: "SpringBoard", migbypass: false)
        } else if rcready {
            autoReinitAfterBackground = false
        }
    }

    func stashKRWToLaunchd(completion: ((Bool) -> Void)? = nil) {
        guard dsready, !rcrunning else {
            completion?(false)
            return
        }
        if ds_is_terminus_active() {
            rcLastError = "Stashing KRW to launchd is a DarkSword socket feature and is not available with the Terminus backend."
            logmsg("(persist) \(rcLastError ?? "")")
            completion?(false)
            return
        }

        rcrunning = true
        rcLastError = nil
        logmsg("(persist) manually transferring KRW primitives to launchd...")

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let success = transfer_krw_to_launchd()

            DispatchQueue.main.async {
                guard let self else { return }
                self.rcrunning = false
                if success {
                    self.rcLastError = nil
                    self.logmsg("(persist) manual KRW transfer to launchd succeeded")
                } else {
                    let error = RemoteCall.lastInitError()
                    self.rcLastError = error
                    if let error, !error.isEmpty {
                        self.logmsg("(persist) manual KRW transfer to launchd failed: \(error)")
                    } else {
                        self.logmsg("(persist) manual KRW transfer to launchd failed")
                    }
                }
                completion?(success)
            }
        }
    }
    
    //  params:
    //  - name: function to call
    //  - args: up to 8 args in registers (x0-x7) and extra args passed to stack pointer
    //  - timeout: timeout in ms
    //  ret: return value from rc
    func rccall(name: String, args: [UInt64] = [], timeout: Int32 = 100) -> UInt64 {
        guard rcready else { return 0 }
        let RTLD_DEFAULT = UnsafeMutableRawPointer(bitPattern: -2)
        let ptr = dlsym(RTLD_DEFAULT, name)
        var argsCopy = args
        return name.withCString { (cName: UnsafePointer<CChar>) -> UInt64 in
            UInt64(argsCopy.withUnsafeMutableBufferPointer { buffer in
                sbProc?.doStable(
                    withTimeout: timeout,
                    functionName: UnsafeMutablePointer(mutating: cName),
                    functionPointer: ptr,
                    args: buffer.baseAddress,
                    argCount: UInt(args.count)
                ) ?? 0
            })
        }
    }
    #endif
}
