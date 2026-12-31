#if os(iOS)
import SwiftUI

struct AstralGooseOverlay: View {
    @AppStorage("goose.enabled") private var enabled = false
    @AppStorage("goose.count") private var count = 1
    @AppStorage("goose.notes") private var notes = true
    @AppStorage("goose.pictures") private var pictures = true
    @AppStorage("goose.limit") private var limit = 3
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var flock: GooseFlock?

    var body: some View {
        if enabled {
            GeometryReader { proxy in
                let options = GooseFlock.Options(count: count, notes: notes, pictures: pictures, limit: limit)
                ZStack(alignment: .topLeading) {
                    if let flock {
                        ForEach(flock.gifts) { gift in
                            Button {
                                self.flock?.dismiss(gift.id)
                            } label: {
                                GooseCard(gift: gift)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Dismiss gift")
                            .position(gift.position)
                        }
                        ForEach(flock.birds.indices, id: \.self) { i in
                            let bird = flock.birds[i]
                            GooseDrawing(step: reduced ? 0 : sin(bird.stride))
                                .scaleEffect(x: bird.direction, y: 1)
                                .position(bird.position)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
                .task(id: options) {
                    flock = GooseFlock(options: options, size: proxy.size)
                }
                .onChange(of: proxy.size) { size in
                    flock = GooseFlock(options: options, size: size)
                }
                .task(id: phase) {
                    guard phase == .active else { return }
                    var previous = ProcessInfo.processInfo.systemUptime
                    while !Task.isCancelled {
                        do { try await Task.sleep(nanoseconds: reduced ? 100_000_000 : 33_333_333) }
                        catch { return }
                        let now = ProcessInfo.processInfo.systemUptime
                        flock?.advance(seconds: (now - previous) * (reduced ? 0.35 : 1))
                        previous = now
                    }
                }
            }
        }
    }
}

private struct GooseDrawing: View {
    let step: CGFloat

    var body: some View {
        ZStack {
            Ellipse().fill(.black.opacity(0.18)).frame(width: 39, height: 9).offset(y: 19)
            ForEach([-1, 1], id: \.self) { side in
                Capsule().fill(.orange).frame(width: 11, height: 5)
                    .offset(x: CGFloat(side) * (6 + step * 5), y: 17 - max(0, CGFloat(side) * step * 4))
            }
            Group {
                Ellipse().frame(width: 36, height: 23).offset(x: -4, y: 5)
                Capsule().frame(width: 12, height: 29).offset(x: 9, y: -5)
                Circle().frame(width: 16, height: 16).offset(x: 12, y: -17)
                Capsule().fill(.orange).frame(width: 11, height: 6).offset(x: 22, y: -15)
                Circle().fill(.black).frame(width: 3, height: 3).offset(x: 14, y: -19)
            }
            .foregroundStyle(.white)
            .offset(y: -abs(step) * 2)
        }
        .frame(width: 60, height: 60)
        .compositingGroup()
        .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
    }
}

private struct GooseCard: View {
    let gift: GooseFlock.Gift
    private static let notes = ["I’ve inspected your icons.", "One crumb, please.", "This tab is mine.", "Honk if you can read this."]
    private static let pictures = ["🪿🍞", "🐣🌱", "🪿👑", "🥖❤️"]

    var body: some View {
        Text(gift.picture ? Self.pictures[gift.index] : Self.notes[gift.index])
            .font(gift.picture ? .system(size: 32) : .callout.bold())
            .foregroundStyle(.black)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.6)
            .padding(8)
            .frame(width: 100, height: 100)
            .background(Color(red: 1, green: 0.95, blue: 0.73), in: RoundedRectangle(cornerRadius: 12))
            .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
    }
}
#endif
