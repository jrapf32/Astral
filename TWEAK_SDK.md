# Programming Tweaks

Two ways to add a tweak are supported.

## 1. Declarative recipe tweaks

Use the existing `TweakCore` recipe format (`Catalog.json` or an imported
`.json` recipe) for tweaks that only expose settings already supported by
`LaraTweakHost` (layout, Snow, IconBounce, Cylinder, Gravity).

When a tweak needs new runtime code, use the Custom Tweak SDK below instead.

## 2. Custom Tweak SDK

A custom tweak is a single Swift definition plus a run closure. The UI, persistence,
RemoteCall handling, and apply/cleanup lifecycle are provided automatically.

1. Add a Swift file under `astral/classes/tweaks/Custom/` (or anywhere under
   `astral/`; Xcode includes synchronized files automatically).
2. Define a `LaraTweakDefinition`:

```swift
import Foundation

enum MyTweak {
    static let definition = LaraTweakDefinition(
        id: "com.example.my-tweak",
        name: "My Tweak",
        author: "Your Name",
        summary: "What this tweak does",
        parameters: [
            .init(id: "enabled", label: "Animate icons",
                  control: .toggle(defaultValue: true)),
            .init(id: "amount", label: "Amount",
                  control: .slider(defaultValue: 1.0, range: 0.25...2.0, step: 0.05)),
            .init(id: "tint", label: "Tint", control: .color(defaultValue: "#FFFFFF")),
        ]
    ) { context in
        guard context.enabled else {
            // Clean up when the user turns the tweak off.
            return
        }
        let amount = context.double("amount", default: 1.0)
        try await context.springBoard { proc in
            // `proc` is the existing SpringBoard RemoteCall session.
            // Call your C helper (bridged in astral-Bridging-Header.h) or the
            // existing r_* helpers here.
            return my_tweak_apply(amount)
        }
    }
}
```

3. Register it in `astral/classes/tweaks/LaraCustomTweaks.swift`:

```swift
enum LaraCustomTweaks {
    static func registerAll(into registry: LaraTweakRegistry) {
        registry.register(MyTweak.definition)
    }
}
```

The tweak now appears in **Host Controls -> Custom Tweaks** with automatic controls.
Switch and parameter values persist in `UserDefaults`. Changing a control runs the
tweak immediately; turning it off calls the same `run` closure with
`context.enabled == false` so you can undo your changes.

### Context helpers

- `context.enabled` — whether the switch is on.
- `context.bool(_:default:)`, `context.double(_:default:)`, `context.string(_:default:)`
  read validated saved values.
- `context.springBoard { proc in ... }` runs code on the existing SpringBoard
  RemoteCall queue (with the app's session locking, timeout, and error reporting).
- `context.startLiveUpdates(interval:background:tick:)` starts a persistent
  RemoteCall tick (for gesture, animation or keep-alive loops). Return `false`
  from `tick` to stop with an error shown in the app. The ticker keeps Lara's
  SpringBoard session alive in the background using the same silent-audio mode
  as Gravity Lite.
- `context.stopLiveUpdates()` stops the ticker; disabling a tweak also stops it
  automatically before `run` is called with `context.enabled == false`.
- `context.log(_:)` writes to Astral’s log.
- `context.manager` — `laramgr.shared`, for session state if needed.

### Actions and custom controls

A tweak can add buttons and custom SwiftUI controls:

```swift
LaraTweakDefinition(
    id: "com.example.tweak", name: "My Tweak", summary: "…",
    actions: [
        .init(id: "reset", title: "Reset", systemImage: "arrow.counterclockwise") { context in
            try await context.springBoard { _ in my_reset() }
        }
    ],
    accessory: { context in AnyView(MyTweakPicker(context: context)) }
) { context in
    // …
}
```

Actions appear under the enabled tweak and can run the same `springBoard`
helpers. The optional `accessory` view is rendered below them; see
`LaraMilkyWayAccessory` for a full app picker example.

### Notes for C/Objective-C helpers

- Keep all UIKit/SpringBoard work inside the `springBoard` closure.
- Add `bool my_tweak_apply(...)` declarations to `astral-Bridging-Header.h`.
- Return `false` (or throw) on failure; the host logs the error under the tweak.
- Long-running or animation effects should install keyed animations/views that can
  be removed using `context.enabled == false`.

## Example: MilkyWay Reborn

MilkyWay Reborn is now a built-in TweakLoader recipe/plugin (`lara.milkyway`)
and appears in the Tweak Loader list. `MilkyWayTweak.m` and
`LaraMilkyWayController` manage its floating windows entirely through
RemoteCall, start a live updater for drag/resize/scene polling, and supply the
`LaraMilkyWayAccessory` SwiftUI app picker. Enabled tweaks are automatically
reapplied when RemoteCall initializes. No dylib injection or extra code signing
is required.
