import Foundation
import Combine
import SwiftUI

/// A control rendered automatically in Host Controls for a registered tweak.
enum LaraTweakControl: Sendable {
    case toggle(defaultValue: Bool)
    case slider(defaultValue: Double, range: ClosedRange<Double>, step: Double)
    case color(defaultValue: String)
    case text(defaultValue: String)

    var initial: String {
        switch self {
        case .toggle(let value): return value ? "true" : "false"
        case .slider(let value, _, _): return String(value)
        case .color(let value), .text(let value): return value
        }
    }

    func validate(_ value: String) -> Bool {
        switch self {
        case .toggle:
            return value == "true" || value == "false"
        case .slider(_, let range, _):
            guard let number = Double(value), number.isFinite else { return false }
            return range.contains(number)
        case .color:
            return value.range(of: "^#[A-Fa-f0-9]{6}$", options: .regularExpression) != nil
        case .text:
            return value.utf8.count <= 256 && !value.contains(where: \.isNewline)
        }
    }
}

struct LaraTweakParameter: Identifiable, Sendable {
    let id: String
    let label: String
    let control: LaraTweakControl

    init(id: String, label: String, control: LaraTweakControl) {
        self.id = id
        self.label = label
        self.control = control
    }

    var initial: String { control.initial }
}

/// A button rendered under an enabled tweak in Custom Tweaks.
struct LaraTweakAction: Identifiable {
    let id: String
    let title: String
    let systemImage: String
    let run: @MainActor (LaraTweakContext) async throws -> Void

    init(id: String, title: String, systemImage: String = "play.fill",
         run: @escaping @MainActor (LaraTweakContext) async throws -> Void) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.run = run
    }
}

/// One self-contained tweak. Add a definition in `LaraCustomTweaks.swift`;
/// Host Controls automatically builds its UI and persists its values.
struct LaraTweakDefinition: Identifiable {
    let id: String
    let name: String
    let author: String
    let summary: String
    let parameters: [LaraTweakParameter]
    let actions: [LaraTweakAction]
    /// Optional extra SwiftUI controls shown while the tweak is enabled.
    let accessory: (@MainActor (LaraTweakContext) -> AnyView)?
    let run: @MainActor (LaraTweakContext) async throws -> Void

    init(id: String, name: String, author: String = "",
                summary: String, parameters: [LaraTweakParameter] = [],
                actions: [LaraTweakAction] = [],
                accessory: (@MainActor (LaraTweakContext) -> AnyView)? = nil,
                run: @escaping @MainActor (LaraTweakContext) async throws -> Void) {
        self.id = id
        self.name = name
        self.author = author
        self.summary = summary
        self.parameters = parameters
        self.actions = actions
        self.accessory = accessory
        self.run = run
    }
}

private final class LaraTweakErrorBox {
    var error: Error?
}

/// Passed to a tweak's `run` closure. `enabled` is false when the user turns
/// the tweak off, so the same closure can either apply or clean up.
@MainActor final class LaraTweakContext {
    let definition: LaraTweakDefinition
    let enabled: Bool
    let manager: laramgr
    private let values: [String: String]

    init(definition: LaraTweakDefinition, enabled: Bool,
         values: [String: String], manager: laramgr) {
        self.definition = definition
        self.enabled = enabled
        self.values = values
        self.manager = manager
    }

    func string(_ key: String, default fallback: String = "") -> String {
        values[key] ?? fallback
    }

    func double(_ key: String, default fallback: Double = 0) -> Double {
        Double(values[key] ?? "") ?? fallback
    }

    func bool(_ key: String, default fallback: Bool = false) -> Bool {
        switch values[key] {
        case "true": return true
        case "false": return false
        default: return fallback
        }
    }

    /// Runs `work` on the existing SpringBoard RemoteCall queue. Return false
    /// from `work` to fail the tweak with the app's normal error reporting.
    func springBoard(_ work: @escaping (RemoteCall) -> Bool) async throws {
        let ok = await withCheckedContinuation { continuation in
            CyanideHomeRuntime.runSpringBoardWithSession(
                manager,
                name: "Custom Tweak · \(definition.name)",
                work: work
            ) { continuation.resume(returning: $0) }
        }
        guard ok else {
            let detail = manager.rcLastError
            throw LoaderError((detail?.isEmpty == false ? detail : nil)
                ?? "\(definition.name) failed. Check Astral’s log.")
        }
    }

    /// Convenience variant allowing a Swift closure to throw.
    func springBoard(_ work: @escaping (RemoteCall) throws -> Void) async throws {
        let box = LaraTweakErrorBox()
        do {
            try await springBoard { proc in
                do { try work(proc); return true }
                catch { box.error = error; return false }
            }
        } catch {
            throw box.error ?? error
        }
    }

    func log(_ message: String) {
        manager.logmsg("[\(definition.name)] \(message)")
    }

    /// Starts a persistent tick on the SpringBoard RemoteCall queue. Returns
    /// false from `tick` to stop with an error in the app's log/UI.
    func startLiveUpdates(interval: TimeInterval,
                          name: String? = nil,
                          background: Bool = true,
                          tick: @escaping (RemoteCall) -> Bool) {
        LaraTweakRuntime.shared.start(
            id: definition.id,
            name: name ?? definition.name,
            interval: interval,
            background: background,
            manager: manager,
            tick: tick
        )
    }

    func stopLiveUpdates() {
        LaraTweakRuntime.shared.stop(id: definition.id)
    }
}

/// Owns live RemoteCall tickers for custom tweaks. Each ticker runs on the
/// serial SpringBoard queue without per-tick log noise, and keeps Lara alive
/// in the background through the existing silent-audio keepalive when needed.
@MainActor
final class LaraTweakRuntime: ObservableObject {
    static let shared = LaraTweakRuntime()

    @Published private(set) var errors: [String: String] = [:]
    private var timers: [String: DispatchSourceTimer] = [:]
    private var backgroundIDs: Set<String> = []
    private var settleModeBeforeTickers: Int32?
    private weak var manager: laramgr?

    private init() {}

    func start(id: String, name: String, interval: TimeInterval,
               background: Bool, manager: laramgr,
               tick: @escaping (RemoteCall) -> Bool) {
        stop(id: id, clearError: true)
        self.manager = manager
        let period = max(0.008, interval)
        let timer = DispatchSource.makeTimerSource(
            queue: CyanideHomeRuntime.springBoardQueue)
        timer.schedule(deadline: .now() + period, repeating: period,
                       leeway: .milliseconds(2))
        timer.setEventHandler { [weak manager] in
            guard let manager else { return }
            guard let ok = CyanideHomeRuntime.runLiveTick(manager, work: tick) else { return }
            if !ok {
                Task { @MainActor in
                    LaraTweakRuntime.shared.stop(
                        id: id, error: "\(name) stopped. Check Astral’s log.")
                }
            }
        }
        if timers.isEmpty {
            let current = ch_r_settle_get_mode()
            if current != 2 {
                settleModeBeforeTickers = current
                ch_r_settle_set_mode(2)
            }
        }
        timers[id] = timer
        if background && backgroundIDs.insert(id).inserted {
            manager.beginCustomTweakBackgroundActivity()
        }
        timer.resume()
    }

    func stop(id: String, clearError: Bool = false, error: String? = nil) {
        if let timer = timers.removeValue(forKey: id) {
            timer.setEventHandler {}
            timer.cancel()
        }
        if timers.isEmpty, let previous = settleModeBeforeTickers {
            settleModeBeforeTickers = nil
            ch_r_settle_set_mode(previous)
        }
        if backgroundIDs.remove(id) != nil {
            manager?.endCustomTweakBackgroundActivity()
        }
        if let error {
            errors[id] = error
        } else if clearError {
            errors[id] = nil
        }
    }

    func isRunning(id: String) -> Bool {
        timers[id] != nil
    }

    func clearError(id: String) {
        errors[id] = nil
    }

    func recordError(id: String, message: String) {
        errors[id] = message
    }

    func stopAll() {
        for id in Array(timers.keys) { stop(id: id) }
    }
}

@MainActor
final class LaraTweakRegistry {
    static let shared: LaraTweakRegistry = {
        let registry = LaraTweakRegistry()
        LaraCustomTweaks.registerAll(into: registry)
        return registry
    }()

    private(set) var tweaks: [LaraTweakDefinition] = []

    private init() {}

    func register(_ tweak: LaraTweakDefinition) {
        guard !tweaks.contains(where: { $0.id == tweak.id }) else { return }
        tweaks.append(tweak)
        tweaks.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

/// Persisted enabled flags and parameter values for registered tweaks.
@MainActor
final class LaraTweakStore: ObservableObject {
    static let shared = LaraTweakStore()

    struct State: Codable {
        var enabled: Set<String> = []
        var values: [String: [String: String]] = [:]
    }

    private static let storageKey = "LaraTweakKit.state"
    @Published private(set) var state = State()
    private let defaults: UserDefaults

    private init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(State.self, from: data) {
            state = decoded
        }
    }

    func isEnabled(_ id: String) -> Bool {
        state.enabled.contains(id)
    }

    func value(_ tweak: LaraTweakDefinition, _ parameter: LaraTweakParameter) -> String {
        state.values[tweak.id]?[parameter.id] ?? parameter.initial
    }

    func values(for tweak: LaraTweakDefinition) -> [String: String] {
        var result: [String: String] = [:]
        for parameter in tweak.parameters {
            result[parameter.id] = value(tweak, parameter)
        }
        return result
    }

    func setEnabled(_ id: String, _ enabled: Bool) {
        var next = state
        if enabled { next.enabled.insert(id) } else { next.enabled.remove(id) }
        commit(next)
    }

    @discardableResult
    func setValue(_ tweak: LaraTweakDefinition, _ parameter: LaraTweakParameter,
                         _ input: String) -> Bool {
        guard parameter.control.validate(input) else { return false }
        var next = state
        var tweakValues = next.values[tweak.id] ?? [:]
        tweakValues[parameter.id] = input
        next.values[tweak.id] = tweakValues
        commit(next)
        return true
    }

    private func commit(_ next: State) {
        state = next
        if let data = try? JSONEncoder().encode(next) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }
}
