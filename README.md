<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/jrapf32/Astral/d4e6bce3a0baec85e81e8bda5d1344250ec57af4/lara/other/media.xcassets/AppIconPreview.imageset/AppIconPreview.png">
    <img src="https://raw.githubusercontent.com/jrapf32/Astral/d4e6bce3a0baec85e81e8bda5d1344250ec57af4/lara/other/media.xcassets/AppIconPreview.imageset/AppIconLight.png" width="116" alt="Astral’s violet glass star">
  </picture>
  <h1>Astral</h1>
  <p><strong>Your iOS. Your universe.</strong></p>
  <p>Preview Home Screen layouts, explore icon themes, and personalize your iPhone or iPad.</p>
  <p>
    <a href="#features">Features</a> ·
    <a href="#astral-ui">New interface</a> ·
    <a href="#app-icons">Icons</a> ·
    <a href="#compatibility">Compatibility</a> ·
    <a href="#feedback">Feedback</a> ·
    <a href="#credits">Credits</a>
  </p>
</div>

**Astral** is the new name for **LARA Terminus**, a community fork of [LARA](https://github.com/rooootdev/lara) maintained by [jrapf32](https://github.com/jrapf32) and [Alexander124234](https://github.com/Alexander124234).

> [!IMPORTANT]
> **Which version am I looking at?** Build 9 (`v0.9.0`) still carries the LARA Terminus release title. [`main1`](https://github.com/jrapf32/Astral/tree/main1) is the default development branch. The new dashboard, onboarding, and light icons are in [`astral`](https://github.com/jrapf32/Astral/tree/astral), a separate redesign in progress.

## Features

| What you want to change | Where to start |
| --- | --- |
| Home Screen layout | Preview the number of rows and columns, dock visibility, glass background, and tint. Save several layouts to compare them. |
| Icons and themes | Browse DarkBoard themes and explore icon shapes, labels, and fonts. |
| Motion | Try Cylinder page transitions and Gravity’s physics effects together, or pick one at a time. |
| System appearance | Explore Liquid Glass, passcode styling, and status bar options. Availability varies by device. |
| Everyday navigation | Search customization settings and star the ones you use most. |
| Astral itself | Choose an app icon, adjust haptics, inspect app storage, and review device information and logs. |

**Layouts are previews.** Saving a layout keeps it inside Astral. It does not rearrange your Home Screen.

## Astral UI

The [redesign branch](https://github.com/jrapf32/Astral/tree/astral) introduces a five-step welcome screen. After the animated star, choose an appearance and accent, pick an icon, decide which dashboard sections start expanded, and finish setup. You can skip setup or revisit it from **Settings → Replay Welcome**.

| Screen | What you’ll find |
| --- | --- |
| **Home** | Device model, battery and charging status, uptime, storage, and a rolling minute of CPU and estimated RAM readings. Tap a section heading to collapse it. |
| **Customize** | Search, favorites, and your five most recently opened customization pages. |
| **Library** | Find saved layouts by name, open them in Astral Studio, or share a text summary of their settings. |
| **Files** | Browse folders, search by name, and preview files. You can hide this tab in Settings. |
| **Settings** | Appearance, app icons, haptics, diagnostics, developer profiles, and a manual version check. |

If **Files** and **Logs** are both tabs, open **Saved Layouts** from Home or Customize to reach the Library.

### Make it yours

- **Appearance** — Follow the system or choose Light, Dark, or OLED Black.
- **Accent** — Choose Violet, Ocean, Rose, Mint, or Amber. Enter a six-digit HEX color or adjust RGB values to save your own swatch. Switching to a preset keeps your custom color.
- **Search** — Tap the magnifying glass or press **⌘K** to find screens, settings, and saved layouts.
- **Update notices** — Astral checks GitHub on launch and when returning from the background. **Ignore** hides the Home header notice until the app fully closes. The check compares version numbers only, so a higher release number may have different features from your branch.

## App icons

Choose a design under **Settings → App Icon**. The redesign pairs each original dark icon with a light version. On supported devices, the Home Screen appearance determines which version you see.

| | Astral Star | Event Horizon | Polaris | Orbital A |
| :--- | :---: | :---: | :---: | :---: |
| **Light** | <img src="https://raw.githubusercontent.com/jrapf32/Astral/d4e6bce3a0baec85e81e8bda5d1344250ec57af4/lara/other/media.xcassets/AppIconPreview.imageset/AppIconLight.png" alt="Astral Star, light" width="76"> | <img src="https://raw.githubusercontent.com/jrapf32/Astral/d4e6bce3a0baec85e81e8bda5d1344250ec57af4/lara/other/media.xcassets/EventHorizonPreview.imageset/EventHorizonLight.png" alt="Event Horizon, light" width="76"> | <img src="https://raw.githubusercontent.com/jrapf32/Astral/d4e6bce3a0baec85e81e8bda5d1344250ec57af4/lara/other/media.xcassets/PolarisPreview.imageset/PolarisLight.png" alt="Polaris, light" width="76"> | <img src="https://raw.githubusercontent.com/jrapf32/Astral/d4e6bce3a0baec85e81e8bda5d1344250ec57af4/lara/other/media.xcassets/OrbitalAPreview.imageset/OrbitalALight.png" alt="Orbital A, light" width="76"> |
| **Dark** | <img src="https://raw.githubusercontent.com/jrapf32/Astral/d4e6bce3a0baec85e81e8bda5d1344250ec57af4/lara/other/media.xcassets/AppIconPreview.imageset/AppIconPreview.png" alt="Astral Star, dark" width="76"> | <img src="https://raw.githubusercontent.com/jrapf32/Astral/d4e6bce3a0baec85e81e8bda5d1344250ec57af4/lara/other/media.xcassets/EventHorizonPreview.imageset/EventHorizonPreview.png" alt="Event Horizon, dark" width="76"> | <img src="https://raw.githubusercontent.com/jrapf32/Astral/d4e6bce3a0baec85e81e8bda5d1344250ec57af4/lara/other/media.xcassets/PolarisPreview.imageset/PolarisPreview.png" alt="Polaris, dark" width="76"> | <img src="https://raw.githubusercontent.com/jrapf32/Astral/d4e6bce3a0baec85e81e8bda5d1344250ec57af4/lara/other/media.xcassets/OrbitalAPreview.imageset/OrbitalAPreview.png" alt="Orbital A, dark" width="76"> |

## Compatibility

Astral uses DarkSword on supported earlier releases and Terminus on supported iOS 27 builds. The table summarizes the project’s reported support. A listed version does not guarantee every feature works on every device.

| iOS version | Project status |
| --- | --- |
| 16.7.2 | Tested on a limited basis |
| Other 16.x builds | Unconfirmed |
| 17.0 through 18.7.1 | Supported range |
| 18.7.2 and later 18.x builds | Unsupported |
| 26.0 through 26.0.1 | Supported range |
| 26.1 and later 26.x builds | Unsupported |
| 27.0 through 27.2.1 | Supported range, device and build dependent |
| 27.3 and newer | Unsupported |

### Known issues

> [!WARNING]
> Astral is experimental. The app can crash, and your device may restart unexpectedly. Keep a current backup of important data.

- RemoteCall can be unstable. Closing Astral from the app switcher has been reported to cause a kernel panic.
- Some customizations can display **Applied** without a visible change.
- Floating Dock and DirtyZero have known issues. Some apps may report JIT status incorrectly.

## Feedback

[Report a bug](https://github.com/jrapf32/Astral/issues/new/choose) or [browse existing issues](https://github.com/jrapf32/Astral/issues). Include your device model, exact iOS version and build, Astral version or branch, and what you expected versus what happened. Remove personal information from screenshots and logs before posting.

## Credits

- [pixelomer’s MobileGoose](https://github.com/pixelomer/MobileGoose) inspired the in-app geese and gift deliveries. Enable MobileGoose in Tweak Loader to show it on Astral’s main tabs. It runs only inside Astral and saves its settings immediately.

**Main developers** · [jrapf32](https://github.com/jrapf32) and [Alexander124234](https://github.com/Alexander124234)

### Original project and contributors

- [rooootdev](https://github.com/rooootdev) and the [original LARA contributors](https://github.com/rooootdev/lara/graphs/contributors) built the foundation for Astral.
- [Revealer-team](https://github.com/Revealer-team) developed Terminus.
- **opa334** contributed the original proof of concept, ChOma, and XPF.
- **AppInstaller iOS** helped with offsets, and **AlfieCG** developed libgrabkernel2.
- **0xjohnny** contributed the OTA update blocker and Terminus ANE backend.
- **ecc521** contributed the slide resolver. **forcequit** contributed RemoteCall work and layout records.

### Motion effects and libraries

- [vishalvinjapuri](https://github.com/vishalvinjapuri) developed [ios-cylinder](https://github.com/vishalvinjapuri/ios-cylinder).
- [Reed Weichler](https://github.com/rweichler) and [Ryan Nair](https://github.com/ryannair05) developed [Cylinder](https://github.com/rweichler/cylinder) and [Cylinder Reborn](https://github.com/ryannair05/Cylinder-Reborn).
- Cylinder effect authors include Beta382, cylgom, gertab, JGTweaks, KnifeOfPi, Qaanol, r_idn, rweichler, supermamon, and ViktorX11.
- [ossieandco](https://github.com/Ping-2o/lara-f2/pull/238) contributed the approach for matching Cylinder Live animations to scrolling.
- [Lua](https://www.lua.org) is developed by Lua.org, PUC-Rio.
- [akusio](https://github.com/akusio) and [34306](https://github.com/34306) created MilkyWay2 and [MilkyWayReborn](https://github.com/34306/MilkyWayReborn), adapted for Astral’s floating windows.

## License

Astral is distributed under the [GNU Affero General Public License v3](LICENSE). See the separate notices for [ios-cylinder](LICENSE_ios_cylinder_AGPL-3.0.txt), [Cylinder](LICENSE-Cylinder), [Lua](LICENSE-Lua), and [other bundled components](astral/licenses).
