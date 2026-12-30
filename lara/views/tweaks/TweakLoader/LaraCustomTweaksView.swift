import SwiftUI

struct LaraCustomTweaksSection: View {
    @ObservedObject private var store = LaraTweakStore.shared
    @ObservedObject private var mgr = laramgr.shared
    @State private var applying: Set<String> = []
    @State private var pending: Set<String> = []
    @State private var failure: String?

    private var tweaks: [LaraTweakDefinition] {
        LaraTweakRegistry.shared.tweaks
    }

    @ViewBuilder
    var body: some View {
        if !tweaks.isEmpty {
            Section {
                ForEach(tweaks) { tweak in
                    let on = Binding<Bool>(
                        get: { store.isEnabled(tweak.id) },
                        set: { newValue in
                            store.setEnabled(tweak.id, newValue)
                            scheduleApply(tweak)
                        }
                    )
                    Toggle(isOn: on) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tweak.name)
                            if !tweak.summary.isEmpty || !tweak.author.isEmpty {
                                Text([tweak.summary, tweak.author].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if store.isEnabled(tweak.id) {
                        ForEach(tweak.parameters) { parameter in
                            parameterView(tweak, parameter)
                        }
                    }
                }
                if let failure {
                    Text(failure)
                        .font(.subheadline)
                        .foregroundStyle(.red)
                }
            } header: {
                Text("Custom Tweaks")
            } footer: {
                Text("Code-defined tweaks registered with LaraTweakKit. Values and switches persist automatically.")
            }
        }
    }

    @ViewBuilder
    private func parameterView(_ tweak: LaraTweakDefinition,
                              _ parameter: LaraTweakParameter) -> some View {
        switch parameter.control {
        case .toggle(let fallback):
            let on = Binding<Bool>(
                get: {
                    let raw = store.value(tweak, parameter)
                    if raw == "true" { return true }
                    if raw == "false" { return false }
                    return fallback
                },
                set: { newValue in
                    if store.setValue(tweak, parameter, newValue ? "true" : "false") {
                        scheduleApply(tweak)
                    }
                }
            )
            Toggle(parameter.label, isOn: on)
        case .slider(_, let range, let step):
            let current = Binding<Double>(
                get: { Double(store.value(tweak, parameter)) ?? range.lowerBound },
                set: { newValue in
                    if store.setValue(tweak, parameter, String(newValue)) {
                        scheduleApply(tweak)
                    }
                }
            )
            VStack(alignment: .leading, spacing: 4) {
                LabeledContent(parameter.label) {
                    Text(String(format: step < 0.1 ? "%.2f" : step < 1 ? "%.1f" : "%.0f", current.wrappedValue))
                        .foregroundStyle(.secondary)
                }
                Slider(value: current, in: range, step: step)
            }
        case .color, .text:
            let current = Binding<String>(
                get: { store.value(tweak, parameter) },
                set: { newValue in
                    if store.setValue(tweak, parameter, newValue) {
                        scheduleApply(tweak)
                    }
                }
            )
            LabeledContent(parameter.label) {
                TextField("Value", text: current)
                    .multilineTextAlignment(.trailing)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
        }
    }

    private func scheduleApply(_ tweak: LaraTweakDefinition) {
        pending.insert(tweak.id)
        guard !applying.contains(tweak.id) else { return }
        applying.insert(tweak.id)
        Task { @MainActor in
            while pending.contains(tweak.id) {
                pending.remove(tweak.id)
                let context = LaraTweakContext(
                    definition: tweak,
                    enabled: store.isEnabled(tweak.id),
                    values: store.values(for: tweak),
                    manager: mgr
                )
                do {
                    try await tweak.run(context)
                    failure = nil
                } catch {
                    failure = "\(tweak.name): \(error.localizedDescription)"
                }
            }
            applying.remove(tweak.id)
        }
    }
}
