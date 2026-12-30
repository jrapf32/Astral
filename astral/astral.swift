//
//  astral.swift
//  lara
//
//  Created by ruter on 23.03.26.
//

import SwiftUI
import UniformTypeIdentifiers

enum taboptions {
    case applying, tweaks, library, files, logs, settings
}

let g_isunsupported: Bool = isunsupported()
var weonadebugbuild_pjbweouttahereexclamationmark: Bool = false

@main
struct AstralApp: App {
    @UIApplicationDelegateAdaptor(LaraAppDelegate.self) private var appDelegate
    @StateObject private var mgr = laramgr.shared
    @StateObject private var iconthememgr = IconThemeManager.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) var scenephase
    @AppStorage("selectedMethod") private var selectedMethod: method = .hybrid
    @AppStorage("keepAlive") private var keepalive: Bool = false
    @AppStorage("showFMInTabs") private var showfmintabs: Bool = true
    @AppStorage("logsdisplaymode") private var logsdisplaymode: logsdisplaymode = .toolbar
    @AppStorage("kernelBackend") private var selectedKernelBackend: kernelbackend = .auto
    @AppStorage("astral.theme") private var theme = "System"
    @AppStorage("astral.accent") private var accent = "Violet"
    @State private var selectedtab: taboptions = .applying
    
    init() {
        #if DEBUG
        weonadebugbuild_pjbweouttahereexclamationmark = true
        #endif
        
        // fix file picker
        if let fixMethod = class_getInstanceMethod(UIDocumentPickerViewController.self, #selector(UIDocumentPickerViewController.fix_init(forOpeningContentTypes:asCopy:))),
           let origMethod = class_getInstanceMethod(UIDocumentPickerViewController.self, #selector(UIDocumentPickerViewController.init(forOpeningContentTypes:asCopy:))) {
            method_exchangeImplementations(origMethod, fixMethod)
        }
        
        if keepalive {
            toggleka()
        }
        
        LocalDiagnostics.register()
        globallogger.capture()
    }
    
    var body: some Scene {
        WindowGroup {
            TabView(selection: $selectedtab) {
                ContentView()
                    .tabItem {
                        Label("Home", systemImage: "wrench.and.screwdriver.fill")
                    }
                    .tag(taboptions.applying)
                
                TweaksView(mgr: mgr)
                    .tabItem {
                        Label("Customize", systemImage: "slider.horizontal.3")
                    }
                    .tag(taboptions.tweaks)

                if !showfmintabs || logsdisplaymode != .tabs {
                    NavigationStack { AstralLibrary() }
                        .tabItem { Label("Library", systemImage: "square.stack.fill") }
                        .tag(taboptions.library)
                }
                if showfmintabs {
                    SantanderView(startPath: "/")
                        .tabItem {
                            Label("Files", systemImage: "folder.fill")
                        }
                        .tag(taboptions.files)
                }
                
                if logsdisplaymode == .tabs {
                    LogsView(logger: globallogger)
                        .tabItem {
                            Label("Logs", systemImage: "terminal")
                        }
                        .tag(taboptions.logs)
                }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                    .tag(taboptions.settings)
            }
            .environment(\.astralTab, $selectedtab)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: selectedtab)
            .accentColor(AstralPalette.color(accent))
            .tint(AstralPalette.color(accent))
            .preferredColorScheme(theme == "System" ? nil : (theme == "Light" ? .light : .dark))
            .environmentObject(mgr)
            .overlay {
                if mgr.showrespring {
                    respringview()
                        .brightness(-1.0)
                        .ignoresSafeArea()
                }
            }
            .sheet(isPresented: Binding(
                get: { logsdisplaymode == .toolbar && mgr.showLogs },
                set: { mgr.showLogs = $0 }
            )) {
                LogsView(logger: globallogger)
            }
            .sheet(isPresented: $iconthememgr.showFixupSheet) {
                IconThemeFixupView()
            }
            .modifier(AstralReleaseMonitor())
            .modifier(AstralWelcomePresenter())
            .onAppear {
                ds_set_kernel_backend(Int32(selectedKernelBackend.rawValue))
                if !isunsupported() {
                    init_offsets()
                    offsets_init()
                    iconthememgr.startPendingFixupIfPossible()
                    // beautiful name root
                    // thanks
                    mgr.hasOffsets = emergencyfixfunctiontobereplacedlateronquestionmark()
                } else {
                    Alertinator.shared.alert(title: "This device is not supported!", body: "We apologize, but this device is currently not supported by Astral. Possible reasons: \n- You are on an unsupported iOS version (Supported: iOS 16.0 - iOS 18.7.1, iOS 26.0 - iOS 26.0.1, iOS 27.0 - iOS 27.2.1) \n- Your device has MIE (A19+ or M5+ on iOS 26 and earlier) \n- Terminus could not match this kernelcache/ANE layout \n- A debugger is attached.", actionLabel: "Exit App", action: { exitinator() })
                }
            }
            .onChange(of: scenephase, perform: handleScenePhase)
            .onReceive(NotificationCenter.default.publisher(
                for: UIApplication.willTerminateNotification)) { _ in
                if mgr.dsready {
                    _ = ds_deinit()
                }
            }
            .onChange(of: mgr.sbxready) { ready in
                if ready {
                    iconthememgr.startPendingFixupIfPossible()
                }
            }
        }
    }
    
    private func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .inactive, .background:
            handlebg()
            globallogger.stopcapture()

        case .active:
            globallogger.capture()
            iconthememgr.startPendingFixupIfPossible()
            mgr.handleSceneBecameActive()

        @unknown default:
            break
        }
    }

    private func handlebg() {
        let keepSpringBoardRemoteCallAlive = UserDefaults.standard.bool(forKey: "keepSpringBoardRemoteCallAliveIOS16")
        if isIOS16() && keepSpringBoardRemoteCallAlive {
            return
        }

        var bgTask: UIBackgroundTaskIdentifier = .invalid

        bgTask = UIApplication.shared.beginBackgroundTask(withName: "RemoteCallCleanup") {
            endbgtask(&bgTask)
        }

        mgr.handleBackgrounded {
            self.endbgtask(&bgTask)
        }
    }

    private func endbgtask(_ task: inout UIBackgroundTaskIdentifier) {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}

// file picker fixes
extension UIDocumentPickerViewController {
    @objc func fix_init(forOpeningContentTypes contentTypes: [UTType], asCopy: Bool) -> UIDocumentPickerViewController {
        return fix_init(forOpeningContentTypes: contentTypes, asCopy: true)
    }
}

// make strings compatiable with errors
extension String: @retroactive Error {}
