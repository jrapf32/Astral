# ✦ Astral — Build 12 (`v0.12.0`)

Build 12 brings the restored Home experience and Gravity/Cylinder improvements from Build 11 together with the iOS 27 kernel panic fix for RemoteCall IPC lookup.

## Highlights

- Fixed a kernel panic during RemoteCall IPC port lookup on 39-bit iOS 27 kernels.
- Fixed Cylinder rotation measurement for 90° rotated icon layers.
- Restored the Astral Home gradient, animated star, collapsible status badges, and clearer dashboard headings.
- Gravity now animates live Home Screen icons once, includes the Dock by default, and adds a Dock Physics setting.
- Cylinder’s effects picker is available directly from its tweak row with search, Combine, and reset controls.
- Fixed the Ink tweak and removed the full-row Dock tint.

## Stability & Kernel

- Correctly decodes zone- and VM-backed `ipc_space` kalloc arrays from their raw PAC-stripped pointer bits.
- Validates the IPC entry index against the decoded table size before reading an entry.
- Removed the unsafe task-offset fallback probe that could chase an arbitrary pointer into an unallocated zone page and panic.
- Fixed the Terminus `sbflush()` panic on termination by suspending kernel access and restoring the socket carrier receive queue before exit.
- Preserved the Build 11 Terminus exit cleanup hooks for `applicationWillTerminate` and `willTerminateNotification`.

## Home & Dashboard

- Added the Astral accent gradient background on Home.
- Restored dashboard section headings and collapsible status cards.
- Moved Device Information above Exploit & RemoteCall.
- Refined status labels and Home layout details.
- Updated version metadata to **Astral 0.12.0 (Build 12)**.

## Gravity

- Animates live Home Screen icons once when applied instead of continuously running the live animation.
- Includes the Dock by default.
- Added **Dock Physics** below **Tilt** in Gravity settings.
- Saves and previews Gravity setting changes, including carrying over the previous Dock preference.

## Cylinder

- Exposed the Cylinder effects picker directly on the Cylinder tweak row.
- Added effect search, Combine support, and reset controls.
- Fixed invalid `cyl_size()` results at 90° rotations by using the intrinsic layer bounds size.

## Ink

- Fixed Ink plugin execution through TweakLoader.
- Added the grayscale icon effect using `CAFilter`.
- Removed the Dock background tint that previously filled the entire Dock row with blue.

## MilkyWay & Split View

- Added the groundwork for injecting a native split layout into the iOS 27 switcher.
- **Split View remains disabled in Build 12** pending further stabilization of the native switcher card behavior.
- Removed the split shortcut from the Home Screen context menu while disabled.
- Hid Split View warnings while the feature is disabled.
- Floating app windows and existing window controls remain available.

## Assets

- Installable IPA: `astralbuild12.ipa`
- Version: `0.12.0`
- Build: `12`
