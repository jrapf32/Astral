import SwiftUI

private struct PreviewNotice: View {
    var body: some View {
        Label("This will attempt the real Terminus kernel exploit on iOS 27.0-27.2.1.", systemImage: "exclamationmark.triangle")
            .font(.footnote).foregroundStyle(.secondary)
    }
}

struct RunPreview: View {
    @EnvironmentObject private var studio: Studio
    @State private var running = false
    @State private var percent = 0

    var body: some View {
        List {
            Section {
                PreviewNotice()
                VStack(spacing: 14) {
                    Image(systemName: percent == 100 ? "checkmark.circle.fill" : "play.circle.fill")
                        .font(.system(size: 52)).foregroundStyle(Color.accentColor)
                    Text(running ? "Running Terminus…" : percent == 100 ? "Exploit complete" : "Ready")
                        .font(.headline)
                    ProgressView(value: Double(percent), total: 100)
                    Text("\(percent)%").monospacedDigit().font(.caption)
                    Button(running ? "Cancel" : percent == 100 ? "Reset" : "Run Exploit") {
                        if running || percent == 100 {
                            running = false
                            percent = 0
                        } else {
                            running = true
                        }
                    }.buttonStyle(.borderedProminent)
                }.padding(.vertical).frame(maxWidth: .infinity)
            }
            Section("Kernel Read Write") {
                LabeledContent("Status", value: ds_is_terminus_active() ? "Active" : "Not run")
                LabeledContent("Kernelcache", value: "Sample")
                LabeledContent("System", value: "Offline")
                LabeledContent("VFS", value: "Offline")
                LabeledContent("Sandbox", value: "Unchanged")
            }
            Section("RemoteCall") { LabeledContent("Status", value: "Disconnected") }
            Section("Actions") { StudioLink(screen: .log); StudioLink(screen: .tools) }
        }
        .task(id: running) {
            guard running else { return }
            percent = 5
            let result = await Task.detached {
                ds_set_kernel_backend(1)
                var r = ds_run()
                if r != 0 {
                    try? await Task.sleep(for: .seconds(1.5))
                    r = ds_run()
                }
                return r
            }.value
            percent = 60
            running = false
            if result == 0 {
                studio.record("Terminus exploit injected")
                // Post-exploit: sandbox escape (Filza-style, same as lara-f2 sbx path)
                percent = 75
                let sbx = await Task.detached {
                    FilzaBackend.escapeSandbox()
                }.value
                percent = 100
                if sbx {
                    studio.record("Sandbox escape ready")
                } else {
                    studio.record("Sandbox escape failed: \(FilzaBackend.lastStatus)", .error)
                }
            } else {
                percent = 100
                studio.record("Exploit injection failed (code \(result))", .error)
            }
        }
        .onDisappear { if running { running = false; percent = 0 } }
    }
}

struct IconGallery: View {
    @State private var selected = Palette.lagoon
    private let icons = ["phone.fill", "camera.fill", "safari.fill", "message.fill", "music.note", "cloud.fill", "clock.fill", "heart.fill"]
    var body: some View {
        List {
            PreviewNotice()
            Section("Icon theme gallery") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 58))], spacing: 14) {
                    ForEach(icons, id: \.self) { icon in
                        Image(systemName: icon).font(.title2).foregroundStyle(.white)
                            .frame(width: 56, height: 56)
                            .background(selected.wash.background(.black)).clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                }.padding(.vertical)
            }
            Section("Explore") {
                ForEach(Palette.allCases, id: \.rawValue) { theme in
                    Button { selected = theme } label: {
                        HStack {
                            Circle().fill(theme.color).frame(width: 20, height: 20)
                            Text(theme.rawValue)
                            Spacer()
                            if theme == selected { Image(systemName: "checkmark") }
                        }
                    }
                }
            }
        }
    }
}

struct ExtraToolsPreview: View {
    @State private var demo = false
    var body: some View {
        List {
            PreviewNotice()
            Section("Network") {
                NavigationLink("FTP Server") {
                    Form {
                        PreviewNotice()
                        Toggle("Show active preview", isOn: $demo)
                        LabeledContent("Demo status", value: demo ? "Simulated activity" : "Stopped")
                        LabeledContent("Connections", value: "0")
                    }.navigationTitle("FTP Server")
                }
            }
            Section("Process") {
                LabeledContent("Process", value: "Lara UI")
                LabeledContent("ASLR", value: "Unavailable")
                LabeledContent("Sandbox", value: "App only")
            }
            Section("Actions") {
                ForEach(["Respring", "Crasher", "Pocket Poster Helper"], id: \.self) { name in
                    LabeledContent(name, value: "Preview only")
                }
            }
        }
    }
}

struct TweakPreview: View {
    let screen: Screen
    @State private var flags: Set<String> = []
    @State private var selection = 0
    @State private var tint: Color = .indigo
    @State private var draft = LayoutDraft()

    private var options: [String] {
        switch screen {
        case .loader: return ["SnowBoard", "Icon labels", "Dock layout", "Status bar clock"]
        case .glass: return ["Enable Solarium Fallback", "Disable Liquid Glass", "Disable Specular Motion", "Disable Outer Refraction", "Disable Solarium HDR", "Disable Liquid Glass on LS Clock", "Disable Liquid Glass on Dock"]
        case .spring: return ["Hide Home Bar", "App Switcher Blur", "Folder Background", "Folder Blur", "CC Module Background", "CC Background Blur", "Library Pod Background", "Notification Banner Background", "Notification Banner Shadow"]
        case .remote: return ["Performance HUD"]
        case .zero: return ["Hide Dock Background",
            "Clear Folder Backgrounds",
            "Clear Widget Config BG",
            "Clear App Library BG",
            "Clear Library Search BG",
            "Clear Spotlight Background",
            "Hide Delete Icon",
            "Clear Passcode Background",
            "Hide Lock Icon",
            "Hide Quick Action Icons",
            "Hide Large Battery Icon",
            "Clear Notification & Widget BGs",
            "Blue Notifcation Shadows",
            "Clear Touch & Alert Backgrounds",
            "Hide Home Bar",
            "Remove Glassy Overlays",
            "Clear App Switcher",
            "Enable Helvetica Font",
            "Disable Emojis",
            "Hide Ringer Icon",
            "Hide Tethering Icon",
            "Clear CC Modules",
            "Disable Slider Icons",
            "Hide Player Buttons",
            "Hide DND Icon",
            "Hide WiFi & Bluetooth Icons",
            "Disable Screen Mirroring Module",
            "Disable Orientation Lock Module",
            "Disable Focus Module",
            "Disable AirDrop Ping",
            "Disable Charge Sound",
            "Disable Low Battery Sound",
            "Disable Payment Sounds",
            "Disable Dialing Sounds",
            "Remove CC Background",
            "Disable ALL Banners",
            "Disable ALL Accent Colors",
            "Break System Font",
            "Break Clock Font",
            "Break SpringBoard names"]
        case .gestalt: return ["Custom Device Name", "Dynamic Island", "Always On Display", "Action Button"]
        case .hidden: return ["Weather", "Compass", "Voice Memos", "Magnifier"]
        case .clean: return ["Cache · 42 MB", "Logs · 3 MB", "Temporary files · 8 MB"]
        case .ota: return ["Automatic Downloads", "Automatic Installation", "Beta Updates"]
        case .time: return ["App Limits", "Downtime", "Share Across Devices"]
        default: return []
        }
    }

    private var choices: [String] {
        switch screen {
        case .remote: return ["9:41", "09:41", "Mon 9:41"]
        case .fonts: return ["Default", "Rounded", "Serif", "Mono"]
        case .gestalt: return ["Original", "iPhone 17 Pro", "iPhone 17 Pro Max", "iPhone Air"]
        case .custom: return ["Sample image", "Sample document", "Sample theme"]
        case .card: return ["Travel", "Everyday", "Rewards"]
        case .decrypt, .limit, .unblock, .jit: return ["Orbit", "Canvas", "Arcade"]
        default: return []
        }
    }

    private var pickerTitle: String {
        switch screen {
        case .remote: return "Date format"
        case .fonts: return "Target Style"
        case .gestalt: return "Device"
        case .custom: return "Sample file"
        case .card: return "Wallet card"
        default: return "Sample apps"
        }
    }

    var body: some View {
        Form {
            PreviewNotice()
            sample
            if !choices.isEmpty {
                Section(pickerTitle) {
                    Picker(pickerTitle, selection: $selection) {
                        ForEach(choices.indices, id: \.self) { index in Text(choices[index]).tag(index) }
                    }.pickerStyle(.inline)
                }
            }
            if !options.isEmpty {
                Section(screen == .loader ? "Library" : "Preview options") {
                    ForEach(options, id: \.self) { name in
                        Toggle(name, isOn: Binding(get: { flags.contains(name) }, set: { enabled in
                            if enabled { flags.insert(name) } else { flags.remove(name) }
                        }))
                    }
                }
            }
            Section {
                Button("Reset preview") {
                    flags.removeAll()
                    selection = 0
                    tint = .indigo
                    draft = LayoutDraft()
                }
            } footer: { Text("Preview choices reset when you leave this page.") }
        }
    }

    @ViewBuilder private var sample: some View {
        switch screen {
        case .spring, .glass, .zero:
            Section("Home Screen") {
                LayoutPreview(draft: layout, hideBar: flags.contains("Hide Home Bar"), clearDock: flags.contains("Hide Dock Background")).frame(maxWidth: .infinity)
                Toggle("Dock", isOn: $draft.dock)
                Stepper("Rows: \(draft.rows)", value: $draft.rows, in: 4...8)
                Stepper("Columns: \(draft.columns)", value: $draft.columns, in: 3...6)
                StudioLink(screen: .layout)
            }
        case .remote:
            HStack {
                Text(choices[selection]).bold()
                Spacer()
                if flags.contains("Performance HUD") { Text("60 FPS").font(.caption.monospaced()) }
                Image(systemName: "wifi")
                Image(systemName: "battery.100")
            }
        case .passcode:
            Section("Keypad theme") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3)) {
                    ForEach(1...12, id: \.self) { key in
                        Text(key == 11 ? "0" : String(key)).font(.title2)
                            .frame(width: 52, height: 52).background(tint.opacity(0.24), in: Circle())
                            .opacity(key == 10 || key == 12 ? 0 : 1)
                    }
                }
                ColorPicker("Key color", selection: $tint)
            }
        case .fonts:
            Text("Lara · Aa Bb 123").font(.system(size: 28, design: designs[selection]))
        case .colors, .card:
            Section("Color preview") {
                Label(screen == .card ? choices[selection] : "System accent", systemImage: screen.symbol)
                    .font(.headline).padding().frame(maxWidth: .infinity, minHeight: 100)
                    .foregroundStyle(.white).background(tint.gradient, in: RoundedRectangle(cornerRadius: 16))
                ColorPicker("Tint", selection: $tint)
            }
        case .time:
            LabeledContent("Sample daily average", value: "2h 35m")
        case .loader:
            StudioLink(screen: .darkboard)
            StudioLink(screen: .presets)
        default:
            Label(screen.rawValue, systemImage: screen.symbol).font(.headline)
        }
    }

    private var designs: [Font.Design] { [.default, .rounded, .serif, .monospaced] }

    private var layout: LayoutDraft {
        var copy = draft
        if flags.contains("Disable Liquid Glass") || flags.contains("Disable Liquid Glass on Dock") || flags.contains("Remove Glassy Overlays") {
            copy.glass = false
        }
        return copy
    }
}
