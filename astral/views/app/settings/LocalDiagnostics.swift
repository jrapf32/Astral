import SwiftUI
import MetricKit

// Keep only the newest reporting period. Never store payloads or stack traces.
final class LocalDiagnostics: NSObject, MXMetricManagerSubscriber {
    private static let subscription: LocalDiagnostics = {
        let subscriber = LocalDiagnostics()
        MXMetricManager.shared.add(subscriber)
        return subscriber
    }()

    static func register() { _ = subscription }

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard let latest = payloads.max(by: { $0.timeStampEnd < $1.timeStampEnd }) else { return }
        let end = latest.timeStampEnd.timeIntervalSince1970
        let crashes = latest.crashDiagnostics?.count ?? 0
        let hangs = latest.hangDiagnostics?.count ?? 0
        DispatchQueue.main.async {
            let defaults = UserDefaults.standard
            guard end > defaults.double(forKey: "diagnostics.end") else { return }
            defaults.set(crashes, forKey: "diagnostics.crashes")
            defaults.set(hangs, forKey: "diagnostics.hangs")
            defaults.set(end, forKey: "diagnostics.end")
        }
    }
}

struct DiagnosticsSummary: View {
    @AppStorage("diagnostics.end") private var end = 0.0
    @AppStorage("diagnostics.crashes") private var crashes = 0
    @AppStorage("diagnostics.hangs") private var hangs = 0

    var body: some View {
        List {
            Section {
                if end > 0 {
                    LabeledContent("Period ending", value: Date(timeIntervalSince1970: end).formatted())
                    LabeledContent("Crashes", value: String(crashes))
                    LabeledContent("Hangs", value: String(hangs))
                    Button("Clear summary", role: .destructive) {
                        end = 0
                        crashes = 0
                        hangs = 0
                    }
                } else {
                    Text("No diagnostic report available yet.")
                }
            } footer: {
                Text("Shows the latest report delivered by iOS. Reports can be delayed. Astral saves only these counts and the report date locally.")
            }
        }
        .navigationTitle("Local Diagnostics")
    }
}
