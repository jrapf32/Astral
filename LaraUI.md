# Lara UI

Open `LaraUI.xcodeproj` in Xcode 26 and select the LaraUI scheme. Choose an iPhone or iPad simulator running iOS 17 or later. On a physical device, select your signing team and a unique bundle identifier. The original project is separate.

The studio works independently of the previous backend. It stores presets and preferences in its own container. Home Screen edits are local previews. Files only works with documents copied into this app. The previous app’s configuration and private files are not automatically imported.

Use Settings → Configuration to export a JSON backup. Import replaces preferences, favorites, haptic options and named presets after confirmation. Only exports from this UI are supported.

Home graphs show the app process, sampled every two seconds while Home is visible. Activity history is limited to 200 local events per launch. The device card falls back to Apple's model identifier for models without a name mapping.

## Smoke tests

- Open each tab, then rotate an iPad and verify sidebar selection.
- Change the palette, edit a layout and save it. Reload it from Library.
- Pin and unpin a screen, relaunch and verify the saved order.
- Export a backup, change a setting and restore it. Try an invalid file and confirm existing settings remain.
- Import a document, preview and share the copy, then delete the copy. Confirm the original is untouched.
- Check the OLED background, alternate icons and haptic feedback on hardware.

## Tweaks and Run previews

Open Home → Run Exploit or Tweaks → Run Exploit in LaraUI. Run Exploit Preview plays a timer animation. Cancel stops it and Reset clears the completed demo. It has no backend. The activity log records completed simulations.

Tweaks mirrors the top-level menu from terminus-ios27-copy at da4a2be. DarkBoard is under Tools. App names, icons, cards and system data are illustrative. Some controls only change their own selection. Preview selections are temporary, while stars and saved layouts use the existing studio preferences. Theme previews remain available in Library.

- Search for JIT and FTP Server, then pin a result and verify it in Library.
- Preview the Home Bar and dock, try a keypad tint and switch DarkBoard palettes.
- Cancel and replay the Run demo. Leave during playback and verify the next visit starts idle.
