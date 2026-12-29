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
