<div align="center">
  <img src="https://github.com/rooootdev/lara/blob/main/lara.png?raw=true" alt="LARA logo" width="160">
  <h1>LARA Terminus</h1>
  <p>Customize your iPhone or iPad with tools for fonts, Home Screen layouts, the status bar, and more.</p>
  <p><a href="#what-were-working-on">Development</a> · <a href="#support">Compatibility</a> · <a href="#features">Features</a> · <a href="#known-issues">Known issues</a> · <a href="#credits">Credits</a></p>
</div>

We’re [jrapf32](https://github.com/jrapf32) and [Alexander124234](https://github.com/Alexander124234), the developers behind this fork of [rooootdev’s LARA](https://github.com/rooootdev/lara). LARA Terminus uses **DarkSword** on supported earlier versions of iOS and **Terminus** on supported iOS 27 builds.

Follow [main1](https://github.com/jrapf32/lara-terminus/tree/main1) for the current app. We’re developing a future redesign separately in [terminus-ios27-ui](https://github.com/jrapf32/lara-terminus/tree/terminus-ios27-ui).

## What we’re working on

| Branch | Current focus |
| --- | --- |
| [main1](https://github.com/jrapf32/lara-terminus/tree/main1) · **Main development (default)** | Bringing together appearance search, icon themes, DarkBoard, Liquid Glass controls, passcode styling, and file transfers over FTP. We’re also testing effects like Snow and Gravity Lite on iPhone. |
| [terminus-ios27](https://github.com/jrapf32/lara-terminus/tree/terminus-ios27) | Improving stability on iOS 27, reducing storage used by temporary files, and adding diagnostics to help explain failures. |
| [terminus-ios27-ui](https://github.com/jrapf32/lara-terminus/tree/terminus-ios27-ui) · **Future app redesign** | Rebuilding the interface in SwiftUI with a device dashboard, tweak previews, a file browser, and appearance preferences. |

These branches are under development. Features vary by branch, device, and iOS build. On some devices a tweak can show **Applied** without a visible change. We’re tracking that behavior alongside Gravity Lite issues on iPhone.

## Support
| iOS Version | Support Status |
| - | - |
| iOS 16.x |  Possible ¹ |
| iOS 16.7.2 |  Tested, needs more testing |
| iOS 17.0 - iOS 18.7.1 | Supported |
| iOS 18.7.2+ | Not Supported |
| iOS 26.0 - iOS 26.0.1 | Supported |
| iOS 26.1+ | Not Supported |
| iOS 27.0 - iOS 27.2.1 | Supported (Terminus ANE backend) ² |
| iOS 27.3+ | Not Supported |

¹ While *technically* affected by the exploit lara abuses, offsets havent been found for these versions and lara therefore doesnt support them.
² iOS 27.x uses the Terminus ANE kernel read/write backend instead of DarkSword. It requires the exact kernelcache for the running device/build (downloaded and cached automatically) and a compatible ANE layout. Terminus derives addresses and carrier geometry at runtime rather than using a fixed device-profile table. Upstream-validated pairs include iPhone 11 / 11 Pro / 11 Pro Max, iPhone SE (2nd generation), iPad mini (A17 Pro), iPhone 18 Pro and iPhone Duo; unsupported or ambiguous layouts fail cleanly at init.

Important Notes:
- YMMV on M-series CPUs. If you are on an M-series device, try going to lara settings, selecting `Modify Offsets`, and setting `t1sz_boot` to `0x11`.
- Issues involving lara not working on either unsupported or *technically* supported versions will be closed immediately.

## Original LARA releases

The links below are for [rooootdev/lara](https://github.com/rooootdev/lara). See [LARA Terminus releases](https://github.com/jrapf32/lara-terminus/releases) for builds published by this fork.
<p align="center">
  <h3>Latest Stable</h3>
  <a href="https://celloserenity.github.io/altdirect/?url=https://raw.githubusercontent.com/rooootdev/lara/refs/heads/main/source.json" target="_blank">
    <img src="https://github.com/CelloSerenity/altdirect/blob/main/assets/png/AltSource_Blue.png?raw=true" alt="Add AltSource" width="200">
  </a>
  <a href="https://github.com/rooootdev/lara/releases/download/0.2/lara_v0.2.ipa" target="_blank">
    <img src="https://github.com/CelloSerenity/altdirect/blob/main/assets/png/Download_White.png?raw=true" alt="Download .ipa" width="200">
  </a>

  <h3>Latest Nightly</h3>
  <a href="https://celloserenity.github.io/altdirect/?url=https://raw.githubusercontent.com/rooootdev/lara/refs/heads/main/source_nightly.json" target="_blank">
    <img src="https://github.com/CelloSerenity/altdirect/blob/main/assets/png/AltSource_Blue.png?raw=true" alt="Add AltSource" width="200">
  </a>
  <a href="https://github.com/rooootdev/lara/releases/download/nightly/lara.ipa" target="_blank">
    <img src="https://github.com/CelloSerenity/altdirect/blob/main/assets/png/Download_White.png?raw=true" alt="Download .ipa" width="200">
  </a>
</p>

## Features
### Implemented
- Font Overwrite
- Custom Overwrite
- Card Overwrite
- File Manager (Full Disk r/w)
- MobileGestalt Editor
- 3 App Bypass
- DirtyZero 2
- 5 App Dock
- Status Bar Tweaks
- Hide labels
- Upside Down
- Floating Dock (Broken)
- Grid App Switcher
- Performance HUD
- JIT Enabler (only for apps with `get-task-allow`)
- OTA Update Disabler
- Screen Time Disabler 
- App Decrypt


### In development
- FTP server for file transfers on [main1](https://github.com/jrapf32/lara-terminus/tree/main1)

## Known Issues
- the kernel may panic when lara is closed from the app switcher.
- dirtyzero does not work.
- apps don't detect JIT enabled however they are enabled.
- remotecall is super bugged and may not work properly.

### Fixes
**kernelcache download fix (manual fallback):**

1. Download the IPSW tool for your device [here](https://github.com/blacktop/ipsw/releases/tag/v3.1.671).
2. Extract the archive.
3. Open Terminal.
4. Navigate to the extracted folder:
   ```sh
   cd /path/to/ipsw_3.1.671_something_something/
   ```
5. Extract the kernel:
   ```sh
   ./ipsw extract --kernel [drag your ipsw here]
   ```
6. Get the kernelcache file.
7. Transfer the kernelcache to your iPhone.
8. In the Files app:
   - Go to "On My iPhone" > "lara"
   - Place the kernelcache file there.
9. Rename the file to `kernelcache` (without extension).

## Tips
- deleting and redownloading kernelcache is known to fix many issues. do this before asking me for support.
- closing and reopening the app can fix font change issues.
- respringing is needed to apply springboard changes such as font changes.

## Credits

- [jrapf32](https://github.com/jrapf32) and [Alexander124234](https://github.com/Alexander124234) maintain LARA Terminus.
- [rooootdev](https://github.com/rooootdev) and the [original LARA contributors](https://github.com/rooootdev/lara/graphs/contributors) built the project this fork is based on.
- opa334 for the kernel exploit poc, ChOma and XPF
- AppInstaller iOS for help with offsets
- AlfieCG for libgrabkernel2
- 0xjohnny for the OTA Update blocker implementation and the Terminus ANE kernel read/write backend
- ecc521 for the freed-page KASLR slide resolver used by Terminus
- forcequit for the Terminus RemoteCall work and layout records
- [Revealer-team](https://github.com/Revealer-team) for developing [Terminus](https://github.com/Revealer-team/Terminus).
- [vishalvinjapuri](https://github.com/vishalvinjapuri) for [ios-cylinder](https://github.com/vishalvinjapuri/ios-cylinder), integrated for the iOS 27 Cylinder page-swipe effects.
- [Reed Weichler](https://github.com/rweichler) and [Ryan Nair](https://github.com/ryannair05) for [Cylinder](https://github.com/rweichler/cylinder) and [Cylinder-Reborn](https://github.com/ryannair05/Cylinder-Reborn), and the effect authors Beta382, cylgom, gertab, JGTweaks, KnifeOfPi, Qaanol, r_idn, rweichler, supermamon and ViktorX11 ([MIT](LICENSE-Cylinder)).
- [ossieandco](https://github.com/Ping-2o/lara-f2/pull/238) for the Cylinder Live scroll-scrubbed animation approach on iOS 27.
- [Lua](https://www.lua.org) by Lua.org, PUC-Rio ([MIT](LICENSE-Lua)).
