# Try Gumpli

This is a development alpha. Start with disposable text and images. No Apple account or Accessibility grant is needed for ordinary copy-and-manual-paste testing. Personal iCloud sync needs separately configured signing; it is not active in the local build.

## Open the Mac app

The built app is `packaging/Gumpli.app`. Quit the isolated demo before opening the regular app; running two instances can conflict over the global shortcut. Other clipboard apps may use the same shortcut, so choose another in Settings if it is unavailable.

```sh
open packaging/Gumpli.app
```

The gum icon appears in the menu bar. Open Library there, or use Shift-Command-V for the quick tray. macOS may ask for clipboard access on newer systems. Direct paste is a separate, optional Accessibility feature.

To explore only sample data, without monitoring your clipboard:

```sh
open -n packaging/Gumpli.app --args --demo --library
```

## Five-minute checklist

1. **Capture and recall:** copy `Gumpli test — first`, then `Gumpli test — second` in TextEdit. Open the tray and find both. Search `first`, select it and press Return. Return to TextEdit and press Command-V; the first text should paste.
2. **Packs:** create a Pack named Test, save the first clip, and save the same clip into a second Pack. Rename it and confirm both show the same title. Remove one membership; the other must remain. Create a new text clip while viewing Test; it should appear there immediately, including after restarting.
3. **Representations:** copy bold text, a screenshot and two files in Finder. Confirm type/preview, rich-text copy, plain-text copy and file references. A file reference is not a cross-device file transfer.
4. **Privacy:** choose Ignore Next Copy, copy disposable text and confirm it is absent. Copy another test string and confirm capture resumed. Pause capture and repeat. Exclude TextEdit temporarily and confirm new TextEdit copies are skipped; remove the exclusion after the test.
5. **Recovery:** quit and reopen Gumpli and confirm saved clips/Packs remain. Export a `.gumpli` archive. Restoring the same archive twice should not duplicate clips. Import Pesty only by choosing its library folder; the source is never modified.

Use only disposable clips when trying Clear History or Delete Everywhere. Pack removal and global deletion have different meanings. The tray's Undo restores supported deletions for five minutes; global deletion is explicit and does not promise recovery from every device.

## Optional direct paste

Enable Paste directly into the active app in Settings, then grant Gumpli Accessibility in macOS settings if you want that behavior. Test in a blank TextEdit document first. Reopen the tray, select a test clip and press Return. If the permission is unavailable, Gumpli should copy honestly and let you complete Command-V manually. Do not infer that a destination consumed text solely from a sent paste event.

## iPhone and iPad

The `GumpliMobile` Xcode scheme builds both devices and the share extension. Simulator compilation is checked in CI. Physical-device installation, App Group sharing and iCloud require your own Apple team configuration; see SIGNING.md. This build is not in TestFlight or the App Store yet.

After installation, use Import Clipboard or another app's Save to Gumpli share action. Test local browsing and copy first, then cross-device sync only on a correctly signed configuration. Do not expect background capture from unrelated iOS apps.

## Report a result

Include app version, macOS/iOS version, which of these steps failed, and what you expected. Screenshots should use test clips. Library → Export Diagnostics exports counts and system version without clip text, names or file paths.
