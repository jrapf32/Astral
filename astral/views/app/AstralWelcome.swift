import SwiftUI
import UIKit

struct AstralWelcomePresenter: ViewModifier {
    @AppStorage("astral.welcome.completed.v1") private var completed = false

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: Binding(
            get: { !completed },
            set: { if !$0 { completed = true } }
        )) {
            AstralWelcome { completed = true }
        }
    }
}

struct AstralIconPair: View {
    let icon: AstralIcon
    var body: some View {
        HStack(spacing: -7) {
            artwork(.light)
            artwork(.dark)
        }
        .accessibilityHidden(true)
    }

    private func artwork(_ scheme: ColorScheme) -> some View {
        Image(icon.preview)
            .resizable()
            .frame(width: 42, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10).stroke(Color.gray.opacity(0.28)) }
            .environment(\.colorScheme, scheme)
    }
}

struct AstralWelcome: View {
    let finish: () -> Void

    @AppStorage("astral.theme") private var theme = "System"
    @AppStorage("astral.accent") private var accent = "Violet"
    @AppStorage("astral.home.device") private var device = true
    @AppStorage("astral.home.performance") private var performance = true
    @AppStorage("astral.home.storage") private var storage = false
    @AppStorage("astral.home.shortcuts") private var shortcuts = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    @State private var step = 0
    @State private var icon = AstralIcon.current
    @State private var changing = false
    @State private var failure: String?

    private var color: Color { AstralPalette.color(accent) }
    private let titles = ["Astral", "Choose your look", "Pick an app icon", "Make Home yours", "Welcome to Astral"]
    private let descriptions = [
        "Choose your colors, icon and dashboard. You can change them anytime in Settings.",
        "Match your device or choose a theme. Try a preset or mix your own color.",
        "Choose one design. The previews show its light and dark versions.",
        "Choose which sections start expanded. Tap a heading on Home to change it later.",
        "Your dashboard is ready. Explore designs in Astral Studio and keep your favorites in Library."
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Back") { move(-1) }
                    .opacity(step == 0 ? 0 : 1).disabled(step == 0)
                Spacer()
                Text("\(step + 1) of 5").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button("Skip") { finish() }
                    .opacity(step == 4 ? 0 : 1).disabled(step == 4)
            }
            .frame(minHeight: 52)
            .foregroundStyle(.primary)
            HStack(spacing: 6) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule().fill(index <= step ? color : Color.secondary.opacity(0.18)).frame(height: 4)
                }
            }
            .accessibilityHidden(true)
            ScrollView {
                VStack(spacing: 22) {
                    if step == 0 || step == 4 { hero }
                    VStack(spacing: 10) {
                        Text(titles[step])
                            .font(.system(.largeTitle, design: .rounded, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        Text(descriptions[step]).foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.center)
                    switch step {
                    case 1: appearance
                    case 2: icons
                    case 3: dashboard
                    case 4:
                        Label("Setup complete", systemImage: "checkmark.circle.fill")
                            .font(.headline).foregroundStyle(.green)
                    default: EmptyView()
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 30)
                .id(step)
                .transition(.opacity)
            }
            Button {
                if step == 4 { finish() } else { move(1) }
            } label: {
                Text(step == 0 ? "Get started" : step == 4 ? "Done" : "Continue")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background {
                        Capsule().fill(color.gradient)
                            .overlay { Capsule().fill(.black.opacity(0.38)) }
                    }
            }
            .buttonStyle(.plain)
            .padding(.vertical, 14)
        }
        .disabled(changing)
        .padding(.horizontal, 22)
        .frame(maxWidth: 560, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .background {
            ZStack {
                if theme == "OLED Black" { Color.black } else { Color(uiColor: .systemGroupedBackground) }
                RadialGradient(colors: [color.opacity(0.20), .clear], center: .top, startRadius: 0, endRadius: 470)
            }.ignoresSafeArea()
        }
        .preferredColorScheme(theme == "System" ? nil : (theme == "Light" ? .light : .dark))
        .tint(color)
        .interactiveDismissDisabled()
        .onChange(of: phase) { newPhase in
            if newPhase == .active && !changing { icon = AstralIcon.current }
        }
        .alert("Couldn’t change the app icon", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private var hero: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduceMotion || phase != .active || step != 0)) { clock in
            let pulse = reduceMotion || step != 0 ? 0.5 : (1 + sin(clock.date.timeIntervalSinceReferenceDate * 1.8)) / 2
            ZStack {
                ForEach(0..<3, id: \.self) { ring in
                    Circle().stroke(color.opacity(0.24 - Double(ring) * 0.06), lineWidth: 1)
                        .frame(width: CGFloat(146 + ring * 36))
                        .scaleEffect(CGFloat(0.96 + pulse * 0.07))
                }
                Image(step == 0 ? "AppIconPreview" : icon.preview)
                    .resizable().frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .shadow(color: color.opacity(0.48), radius: CGFloat(10 + pulse * 14))
                    .scaleEffect(CGFloat(0.96 + pulse * 0.08))
            }
            .frame(height: 230)
        }
        .accessibilityHidden(true)
    }

    private var appearance: some View {
        VStack(spacing: 18) {
            Picker("Appearance", selection: $theme.astralFeedback()) {
                ForEach(["System", "Light", "Dark", "OLED Black"], id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.menu)
            .tint(Color.primary)
            .frame(maxWidth: .infinity)
            Divider()
            AstralSwatches(selection: $accent.astralFeedback())
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    private var icons: some View {
        VStack(spacing: 10) {
            ForEach(AstralIcon.allCases, id: \.self) { choice in
                Button { select(choice) } label: {
                    HStack(spacing: 14) {
                        AstralIconPair(icon: choice)
                        Text(choice.title).font(.headline)
                        Spacer(minLength: 0)
                        if choice == icon {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(color)
                        }
                    }
                    .padding(14)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                    .overlay {
                        RoundedRectangle(cornerRadius: 18).stroke(choice == icon ? color : .clear, lineWidth: 2)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(icon == choice ? .isSelected : [])
                .disabled(!UIApplication.shared.supportsAlternateIcons)
            }
            if changing { ProgressView("Changing icon…") }
            if !UIApplication.shared.supportsAlternateIcons {
                Text("Icon switching is unavailable on this installation. You can continue with the current icon.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var dashboard: some View {
        VStack(spacing: 15) {
            Toggle(isOn: $device.astralFeedback()) { AstralRow("Device details", "iphone") }
            Divider()
            Toggle(isOn: $performance.astralFeedback()) { AstralRow("Live performance", "chart.xyaxis.line") }
            Divider()
            Toggle(isOn: $storage.astralFeedback()) { AstralRow("Astral app data", "internaldrive.fill") }
            Divider()
            Toggle(isOn: $shortcuts.astralFeedback()) { AstralRow("Shortcuts", "square.grid.2x2.fill") }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    private func move(_ delta: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
            step = min(4, max(0, step + delta))
        }
    }

    @MainActor private func select(_ choice: AstralIcon) {
        guard !changing, choice != icon, UIApplication.shared.supportsAlternateIcons else { return }
        changing = true
        Task { @MainActor in
            defer { changing = false; icon = AstralIcon.current }
            do {
                try await UIApplication.shared.setAlternateIconName(choice.alternateName)
                Haptic.shared.feedback(.settings)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
