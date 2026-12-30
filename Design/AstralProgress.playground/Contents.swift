import SwiftUI
import PlaygroundSupport

struct AstralProgress: View {
    let percent: Int
    var failed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shake = false

    private var value: Int { min(100, max(0, percent)) }
    private var complete: Bool { !failed && value == 100 }
    private var lavender: Color { Color(red: 0.72, green: 0.61, blue: 1) }
    private var color: Color { failed ? .red : complete ? .green : lavender }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if failed {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.red)
                } else if complete {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else if reduceMotion {
                    Image(systemName: "hourglass").foregroundStyle(lavender)
                } else {
                    ProgressView().progressViewStyle(.circular).tint(lavender)
                }
            }
            .font(.title3)
            .frame(width: 24, height: 24)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: complete)

            GeometryReader { proxy in
                let width = proxy.size.width * CGFloat(value) / 100
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.15))
                    Capsule().fill(color).frame(width: width)
                    if !failed && !complete && value > 0 {
                        Circle().fill(lavender)
                            .shadow(color: lavender, radius: 4)
                            .offset(x: max(0, width - 4))
                    }
                }
                .animation(reduceMotion ? nil : .linear(duration: 0.08), value: value)
            }
            .frame(height: 4)

            Text("\(value)%")
                .font(.subheadline.monospacedDigit().weight(.medium))
                .foregroundStyle(failed || complete ? color : Color.white)
                .fixedSize()
                .frame(minWidth: 48, alignment: .trailing)
        }
        .padding(16)
        .background(Color(white: 0.115), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .offset(x: shake ? 3 : 0)
        .onChange(of: failed) { error in
            guard error && !reduceMotion else { return }
            withAnimation(.linear(duration: 0.055).repeatCount(5, autoreverses: true)) { shake = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { shake = false }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(failed ? "Failed" : complete ? "Complete" : "Progress")
        .accessibilityValue(Text("\(value) percent"))
    }
}

struct AstralPreview: View {
    @State private var percent = 0
    @State private var failed = false
    @State private var run = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Astral").font(.title.bold())
            AstralProgress(percent: percent, failed: failed)
            HStack {
                Button("Replay") { failed = false; percent = 0; run += 1 }
                Button("Preview failure") { failed = true; run += 1 }
                    .disabled(failed || percent == 100)
            }
            .buttonStyle(.bordered)
        }
        .padding(20)
        .frame(width: 380, height: 260)
        .background(Color.black)
        .preferredColorScheme(.dark)
        .task(id: run) {
            guard !failed else { return }
            for step in 0...100 {
                guard !Task.isCancelled && !failed else { return }
                percent = step
                do { try await Task.sleep(nanoseconds: 65_000_000) }
                catch { return }
            }
        }
    }
}

PlaygroundPage.current.setLiveView(AstralPreview())
