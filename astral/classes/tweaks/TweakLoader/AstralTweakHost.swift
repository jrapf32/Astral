import Foundation

enum LaraEffect: Equatable, Sendable {
    case columns(Int), scale(Double), radius(Double?), hideLabels(Bool)
    case customIcons(IconTheme, enabled: Bool)
    case gravity(Gravity?)
    case snow(Snow?), iconBounce(Double?), cylinder(Cylinder?)
    case ink(Ink?)
    case milkyway(Bool)

    struct Snow: Equatable, Sendable, Codable {
        let flakes: Double
        let speed: Double
        let rgb: UInt32
    }

    struct Cylinder: Equatable, Sendable, Codable {
        let rotation: Double
        let reverse: Bool
    }

    struct Gravity: Equatable, Sendable {
        let magnitude: Double
        let angle: Double
        var includeDock: Bool = true
        var includeControlCenter: Bool = false
    }

    struct Ink: Equatable, Sendable, Codable {
        let grayscale: Bool
        let rgb: UInt32
    }
}

@MainActor protocol LaraEffectRunner {
    var target: AnyObject? { get }
    func run(_ effect: LaraEffect) async throws
}

/// Only enabled recipe settings own preferences. A SnowBoard Lite selection
/// requires a separate, explicit link from Host Controls.
@MainActor
final class LaraTweakHost: TweakHost {
    enum Preference: String, CaseIterable {
        case scale = "ch_layout_home_scale"
        case radius = "ch_layout_icon_radius"
        case columns = "ch_sbc_cols"
        case hideLabels = "ch_sbc_hide_labels"

        var recordKey: String {
            switch self {
            case .scale: return "TweakLoader.homeScaleOverride"
            case .radius: return "TweakLoader.radiusOverride"
            case .columns: return "TweakLoader.columnsOverride"
            case .hideLabels: return "TweakLoader.hideLabelsOverride"
            }
        }

        func effect(_ value: NSNumber?) -> LaraEffect {
            switch self {
            case .scale: return .scale((value?.doubleValue ?? 100) / 100)
            case .radius: return .radius(value?.doubleValue)
            case .columns: return .columns(value?.intValue ?? 4)
            case .hideLabels: return .hideLabels(value?.boolValue ?? false)
            }
        }
    }

    enum Status: Equatable {
        case inactive, saved(NSNumber), outsideRange, editedElsewhere

        var isSaved: Bool {
            if case .saved = self { return true }
            return false
        }
    }

    struct Plugins: Equatable, Codable {
        var snow: LaraEffect.Snow?
        var lift: Double?
        var cylinder: LaraEffect.Cylinder?
        var ink: LaraEffect.Ink?
        var milkyway: Bool?

        init() {}

        init(_ snapshot: HostSnapshot) {
            let settings = snapshot.settings
            if let flakes = settings[.flakes].flatMap(Double.init) {
                let color = settings[.snowColor] ?? "#FFFFFF"
                snow = .init(flakes: flakes, speed: snapshot.number(.speed, default: 1),
                             rgb: UInt32(color.dropFirst(), radix: 16) ?? 0xFFFFFF)
            }
            if settings[.bounce] == "true" { lift = snapshot.number(.lift, default: 17) }
            if let rotation = settings[.rotation].flatMap(Double.init) {
                cylinder = .init(rotation: rotation, reverse: settings[.reverse] == "true")
            }
            if settings[.grayscale] != nil || settings[.accent] != nil {
                let color = settings[.accent] ?? "#4262DB"
                ink = .init(grayscale: settings[.grayscale] != "false",
                            rgb: UInt32(color.dropFirst(), radix: 16) ?? 0x4262DB)
            }
            if settings[.milkyway] == "true" { milkyway = true }
        }
    }

    private struct Value: Equatable {
        var current: NSNumber?
        var last: NSNumber?
        var original: NSNumber?
    }

    private struct Step {
        let key: Preference?
        let apply: LaraEffect
        let undo: LaraEffect
    }

    private let defaults: UserDefaults
    private let runner: any LaraEffectRunner
    private weak var lastTarget: AnyObject?
    // The session owns this ticket only until its manifest write completes.
    // Never retain a previous transaction or its process from the host.
    private final class Rollback {
        var restore: (@MainActor () async throws -> Void)?
    }
    private weak var pending: Rollback?
    private static let gravityKey = "TweakLoader.gravityOverride"
    private static let pluginsKey = "TweakLoader.plugins"
    private static let recoveryKey = "TweakLoader.pendingPluginCleanup"
    private var pendingCleanup: Set<Setting> = [] {
        didSet {
            defaults.set(pendingCleanup.isEmpty ? nil : pendingCleanup.map(\.rawValue),
                         forKey: Self.recoveryKey)
        }
    }
    private(set) var plugins = Plugins()
    private(set) var needsRecovery = false
    var confirmed: Bool { !needsRecovery && lastTarget != nil && lastTarget === runner.target }
    private(set) var status: [Preference: Status] = [:]
    private(set) var gravity: LaraEffect.Gravity?
    private var currentIcons: IconTheme?
    private var currentIconsEnabled = false
    var isAvailable: Bool { runner.target != nil }
    var name: String {
        if needsRecovery { return "Check device · Rollback incomplete" }
        let managed = gravity != nil || plugins != Plugins() || currentIconsEnabled || status.values.contains(where: \.isSaved)
        if !confirmed && managed {
            return "Device unconfirmed · Reapply"
        }
        return managed
            ? "Preview + SpringBoard" : "Preview only"
    }

    init(defaults: UserDefaults = .standard, runner: any LaraEffectRunner) {
        self.defaults = defaults
        self.runner = runner
        // Reopening offline must not silently drop a pending stop.
        pendingCleanup = Set((defaults.stringArray(forKey: Self.recoveryKey) ?? [])
            .compactMap(Setting.init(rawValue:))).intersection([.flakes, .bounce, .rotation, .milkyway, .grayscale])
        needsRecovery = !pendingCleanup.isEmpty
        if let data = defaults.data(forKey: Self.pluginsKey),
           let saved = try? PropertyListDecoder().decode(Plugins.self, from: data) {
            plugins = saved
        }
        if let saved = defaults.dictionary(forKey: Self.gravityKey) as? [String: Double],
           let magnitude = saved["magnitude"], let angle = saved["angle"] {
            let legacyDock = defaults.object(forKey: "ch_gravity_dock") as? Bool ?? true
            gravity = .init(magnitude: magnitude, angle: angle,
                            includeDock: saved["includeDock"].map { $0 != 0 } ?? legacyDock,
                            includeControlCenter: saved["includeControlCenter"].map { $0 != 0 } ?? false)
        }
    }

    private func savePlugins(_ value: Plugins) {
        plugins = value
        defaults.set(value == Plugins() ? nil : try? PropertyListEncoder().encode(value), forKey: Self.pluginsKey)
    }

    private func saveGravity(_ value: LaraEffect.Gravity?) {
        gravity = value
        defaults.set(value.map { ["magnitude": $0.magnitude, "angle": $0.angle, "includeDock": $0.includeDock ? 1.0 : 0.0,
                                  "includeControlCenter": $0.includeControlCenter ? 1.0 : 0.0] }, forKey: Self.gravityKey)
    }

    private func read(_ key: Preference) -> Value {
        let record = defaults.dictionary(forKey: key.recordKey)
        return Value(current: defaults.object(forKey: key.rawValue) as? NSNumber,
                     last: record?["last"] as? NSNumber, original: record?["original"] as? NSNumber)
    }

    private func write(_ value: Value, to key: Preference) {
        defaults.set(value.current, forKey: key.rawValue)
        if let last = value.last {
            var record: [String: Any] = ["last": last]
            record["original"] = value.original
            defaults.set(record, forKey: key.recordKey)
        } else {
            defaults.removeObject(forKey: key.recordKey)
        }
    }

    func apply(_ snapshot: HostSnapshot) async throws {
        try await transact(snapshot, force: false)
    }

    func reapply(_ snapshot: HostSnapshot) async throws {
        try await transact(snapshot, force: true)
    }

    private func transact(_ snapshot: HostSnapshot, force: Bool) async throws {
        let settings = snapshot.settings
        for key in Setting.allCases {
            if let value = settings[key] { try key.validate(value) }
        }
        let target = runner.target
        let newSession = force || !confirmed
        let before = Dictionary(uniqueKeysWithValues: Preference.allCases.map { ($0, read($0)) })
        var after = before
        var nextStatus = status
        var steps: [Step] = []

        func plan(_ key: Preference, _ value: NSNumber?, supported: Bool = true, relayout: Bool = false) {
            guard let old = before[key] else { return }
            let owned = old.last != nil && old.current == old.last
            let next: Value
            if let value, supported {
                if old.last == value && !owned {
                    nextStatus[key] = .editedElsewhere
                    return
                }
                nextStatus[key] = .saved(value)
                if !newSession && !relayout && old.last == value { return }
                next = Value(current: value, last: value,
                             original: owned ? old.original : old.current)
            } else {
                nextStatus[key] = supported ? .inactive : .outsideRange
                next = Value(current: owned ? old.original : old.current)
                after[key] = next
                guard owned else { return }
            }
            after[key] = next
            steps.append(Step(key: key, apply: key.effect(next.current),
                              undo: key.effect(old.current)))
        }

        // Grid relayout can reset scale and labels. Apply these in the same
        // order on rollback, without arranging pages or moving Dock apps.
        let columns = settings[.columns].flatMap(Double.init)
        plan(.columns, columns.map { NSNumber(value: Int($0)) },
             supported: columns.map { (3...7).contains($0) } ?? true)
        let scale = settings[.scale].flatMap(Double.init)
        plan(.scale, scale.map { NSNumber(value: ($0 * 100).rounded()) },
             supported: scale.map { (0.3...1.5).contains($0) } ?? true, relayout: !steps.isEmpty)
        let radius = settings[.radius].flatMap(Double.init)
        plan(.radius, radius.map { NSNumber(value: $0) },
             supported: radius.map { (0...30).contains($0) } ?? true, relayout: !steps.isEmpty)
        plan(.hideLabels, settings[.hideLabels].flatMap(Bool.init).map(NSNumber.init(value:)),
             relayout: !steps.isEmpty && settings[.hideLabels] == "true")

        let nextGravity = settings[.gravity].flatMap(Double.init).map {
            LaraEffect.Gravity(magnitude: $0 / 16, angle: .pi / 2 + snapshot.number(.tilt) * .pi / 180,
                               includeDock: settings[.dockPhysics] != "false",
                               includeControlCenter: settings[.controlCenterPhysics] == "true")
        }
        let layoutWillStopGravity = steps.contains {
            $0.key == .columns || $0.key == .scale || $0.key == .radius
        }

        let nextPlugins = Plugins(snapshot)
        // Relayout or a theme refresh can replace live icon views. Reinstall
        // their keyed animations last, after the same dependencies on undo.
        let refreshIcons = newSession || steps.contains { $0.key != nil }
        if pendingCleanup.contains(.flakes) || plugins.snow != nextPlugins.snow || (newSession && nextPlugins.snow != nil) {
            steps.append(Step(key: nil, apply: .snow(nextPlugins.snow), undo: .snow(plugins.snow)))
        }
        if pendingCleanup.contains(.bounce) || plugins.lift != nextPlugins.lift || (refreshIcons && nextPlugins.lift != nil) {
            steps.append(Step(key: nil, apply: .iconBounce(nextPlugins.lift), undo: .iconBounce(plugins.lift)))
        }
        let cylinderWillApply = pendingCleanup.contains(.rotation) ||
            plugins.cylinder != nextPlugins.cylinder || (refreshIcons && nextPlugins.cylinder != nil)
        if cylinderWillApply {
            steps.append(Step(key: nil, apply: .cylinder(nextPlugins.cylinder), undo: .cylinder(plugins.cylinder)))
        }
        if pendingCleanup.contains(.grayscale) || plugins.ink != nextPlugins.ink ||
            (refreshIcons && nextPlugins.ink != nil) {
            steps.append(Step(key: nil, apply: .ink(nextPlugins.ink), undo: .ink(plugins.ink)))
        }
        // Cylinder must run before Gravity so its icon-list layout is stable
        // before Gravity captures page snapshots. Re-run Gravity whenever
        // Cylinder is installed, and LaraSpringBoard rebinds Cylinder's
        // existing table to the new snapshots after Gravity finishes.
        if gravity != nextGravity || (newSession && nextGravity != nil) ||
            (layoutWillStopGravity && nextGravity != nil) ||
            (cylinderWillApply && nextGravity != nil) {
            steps.append(Step(key: nil, apply: .gravity(nextGravity), undo: .gravity(gravity)))
        }
        let nextMilkyway = nextPlugins.milkyway != nil
        if pendingCleanup.contains(.milkyway) ||
            (plugins.milkyway != nil) != nextMilkyway ||
            (newSession && nextMilkyway) {
            steps.append(Step(key: nil,
                              apply: .milkyway(nextMilkyway),
                              undo: .milkyway(plugins.milkyway != nil)))
        }

        let nextIconsEnabled = snapshot.iconsEnabled && !snapshot.icons.images.isEmpty
        let previousIcons = currentIcons
        let previousIconsEnabled = currentIconsEnabled
        if newSession || previousIconsEnabled != nextIconsEnabled ||
            (nextIconsEnabled && previousIcons != snapshot.icons) {
            if nextIconsEnabled || previousIconsEnabled {
                steps.append(Step(key: nil,
                                  apply: .customIcons(snapshot.icons, enabled: nextIconsEnabled),
                                  undo: .customIcons(previousIcons ?? snapshot.icons,
                                                     enabled: previousIconsEnabled)))
            }
        }

        guard steps.isEmpty || target != nil else { throw Self.offline }
        var expected = before
        let restore: @MainActor ([Step]) async throws -> Void = {
            [self, status, gravity, plugins, needsRecovery, pendingCleanup, weak lastTarget, weak target, after, previousIcons, previousIconsEnabled] attempted in
            // A setter may have partially succeeded even if it returned false.
            // Never send undo to a different SpringBoard or overwrite a manual edit.
            var errors: [String] = []
            for key in Preference.allCases where before[key] != after[key] {
                if read(key) == after[key], let old = before[key] { write(old, to: key) }
            }
            var cleanup = pendingCleanup
            // If a layout call failed before the icon steps, restoring the
            // layout can still replace the previous animated views.
            var undoSteps = attempted
            if attempted.contains(where: { $0.key != nil }) {
                for step in steps.dropFirst(attempted.count) {
                    switch step.undo {
                    case .iconBounce(.some), .cylinder(.some): undoSteps.append(step)
                    default: break
                    }
                }
            }
            for step in undoSteps {
                if let key = step.key, read(key) != before[key] { continue }
                do {
                    guard let target, runner.target === target else { throw Self.offline }
                    try await runner.run(step.undo)
                    guard runner.target === target else { throw Self.offline }
                } catch {
                    // A failed first apply can leave an effect even though
                    // the saved configuration has no corresponding value.
                    switch step.undo {
                    case .snow: cleanup.insert(.flakes)
                    case .iconBounce: cleanup.insert(.bounce)
                    case .cylinder: cleanup.insert(.rotation)
                    case .ink: cleanup.insert(.grayscale)
                    case .milkyway: cleanup.insert(.milkyway)
                    default: break
                    }
                    errors.append(error.localizedDescription)
                }
            }
            if self.pendingCleanup != cleanup { self.pendingCleanup = cleanup }
            self.status = status
            if self.currentIcons != previousIcons { self.currentIcons = previousIcons }
            if self.currentIconsEnabled != previousIconsEnabled { self.currentIconsEnabled = previousIconsEnabled }
            if self.gravity != gravity { saveGravity(gravity) }
            if self.plugins != plugins { savePlugins(plugins) }
            self.needsRecovery = needsRecovery || !errors.isEmpty
            self.lastTarget = errors.isEmpty ? lastTarget : nil
            if !errors.isEmpty { throw LoaderError(errors.joined(separator: " ")) }
        }

        var attempted: [Step] = []
        do {
            for step in steps {
                guard let target, runner.target === target else { throw Self.offline }
                if let key = step.key {
                    guard read(key) == before[key], let value = after[key] else {
                        throw LoaderError("A Astral preference changed during apply. Try again.")
                    }
                    // Effects read sibling layout preferences (e.g. the shape
                    // radius reads the current scale), so publish all changed
                    // preferences before invoking the effect. Rollback restores
                    // `before` before running undo steps.
                    write(value, to: key)
                    expected[key] = value
                }
                attempted.append(step)
                try await runner.run(step.apply)
                guard runner.target === target else { throw Self.offline }
            }
            for key in Preference.allCases where read(key) != expected[key] {
                throw LoaderError("A Astral preference changed during apply.")
            }
        } catch {
            let failure = error
            do { try await restore(attempted) }
            catch { throw LoaderError("\(failure.localizedDescription) Rollback incomplete. \(error.localizedDescription)") }
            throw failure
        }
        for key in Preference.allCases where before[key] != after[key] {
            if let value = after[key] { write(value, to: key) }
        }
        pending?.restore = { [attempted] in try await restore(attempted) }
        pending = nil
        if !pendingCleanup.isEmpty { pendingCleanup = [] }
        needsRecovery = false
        status = nextStatus
        if gravity != nextGravity { saveGravity(nextGravity) }
        if plugins != nextPlugins { savePlugins(nextPlugins) }
        if nextIconsEnabled {
            if currentIcons != snapshot.icons { currentIcons = snapshot.icons }
        }
        if currentIconsEnabled != nextIconsEnabled { currentIconsEnabled = nextIconsEnabled }
        lastTarget = target
    }

    private static let offline = LoaderError("SpringBoard RemoteCall is unavailable. Initialize it on Astral’s first tab (wrench icon), then reapply.")

    func makeRollback(for snapshot: HostSnapshot) -> @MainActor () async throws -> Void {
        let ticket = Rollback()
        pending = ticket
        return {
            guard let restore = ticket.restore else { throw LoaderError("Missing Astral rollback.") }
            ticket.restore = nil
            try await restore()
        }
    }
}
