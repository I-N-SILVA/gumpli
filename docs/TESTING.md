# Try Gumpli

This is a development alpha. Start with disposable text and images. No Apple account or Accessibility grant is needed for ordinary copy-and-manual-paste testing. Personal iCloud sync needs separately configured signing; it is not active in the local build.

## Open the Mac app

For the installer, follow INSTALL.md: quit the old copy, open the DMG, drag into Applications, eject the image and launch the installed app. Reopen Getting Started from the question-mark button to try the new guide without resetting content.

The built app is `packaging/Gumpli.app`, or use `Open Gumpli.command`. Its capture status should say **Capturing on this Mac**. Other clipboard apps may use the same shortcut, so choose another in Settings if it is unavailable.

If the window says **Gumpli Preview · Capture is off**, it contains isolated sample data. Click **Use My Clipboard** to open the real library. Copies made during sample mode were deliberately not recorded and cannot be recovered from that preview. Opening the app again while the preview is running now surfaces this explanation. Avoid running multiple instances at once.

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

## Motion and capture-state checks

- Hover and press a library card: it lifts and compresses slightly without moving neighbouring cards. Selection and detail changes should feel immediate.
- Copy a clip or save into a Pack: feedback appears after completion, and the mascot gives one short elastic response. Repeated Copy actions should each acknowledge the action.
- Enable macOS Reduce Motion: the card transforms, mascot response and detail movement should stop. No workflow should depend on an animation completing.
- Pause using the library banner, copy test text, and confirm it is absent. Resume, copy a different string, and confirm it appears while the library stays open. The last-capture indicator should update.
- In sample mode, confirm capture is explicitly off in the title, banner, tray footer and menu. Use My Clipboard should open an independent real library without importing the samples.

Use only disposable clips when trying Clear History or Delete Everywhere. Pack removal and global deletion have different meanings. The tray's Undo restores supported deletions for five minutes; global deletion is explicit and does not promise recovery from every device.

## Optional direct paste

Enable Paste directly into the active app in Settings, then grant Gumpli Accessibility in macOS settings if you want that behavior. Test in a blank TextEdit document first. Reopen the tray, select a test clip and press Return. If the permission is unavailable, Gumpli should copy honestly and let you complete Command-V manually. Do not infer that a destination consumed text solely from a sent paste event.

## iPhone and iPad

The `GumpliMobile` Xcode scheme builds both devices and the share extension. Simulator compilation is checked in CI. Physical-device installation, App Group sharing and iCloud require your own Apple team configuration; see SIGNING.md. This build is not in TestFlight or the App Store yet.

After installation, use Import Clipboard or another app's Save to Gumpli share action. Test local browsing and copy first, then cross-device sync only on a correctly signed configuration. Do not expect background capture from unrelated iOS apps.

## Report a result

Include app version, macOS/iOS version, which of these steps failed, and what you expected. Screenshots should use test clips. Library → Export Diagnostics exports counts and system version without clip text, names or file paths.
