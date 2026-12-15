# Clipboard references and next improvements

Reviewed for Gumpli on 14 December 2026. Repository source presence is not evidence that every feature is shipped or bug-free.

## References and license boundary

- [Maccy](https://github.com/p0deje/Maccy), MIT, reference commit `4f63376667ef8f104f3e211d615551b1983df0ef`. Its [capture path](https://github.com/p0deje/Maccy/blob/4f63376667ef8f104f3e211d615551b1983df0ef/Maccy/Clipboard.swift), [capture tests](https://github.com/p0deje/Maccy/blob/4f63376667ef8f104f3e211d615551b1983df0ef/MaccyTests/ClipboardTests.swift), and configurable pasteboard-type exclusions provide useful behavior and testing references.
- [Clipbara](https://github.com/mobrava/Clipbara), GPL-3.0, reference commit `ced473b42f1555811967f43fc789c96de869afc2`. Its separate shared library, explicit mobile capture, native preview flow, and [private-pasteboard regression tests](https://github.com/mobrava/Clipbara/blob/ced473b42f1555811967f43fc789c96de869afc2/Tests/ClipQueuePasteboardTests.swift) are useful product/testing references.

Gumpli remains MIT. No Clipbara source or assets are copied. The new controls and capture hardening are independent implementations; no Maccy source is copied either. These references do not change Gumpli's attribution to Pesty and its companion adaptations.

## Changes made now

| Reference idea | Gumpli implementation |
|---|---|
| Maccy's one-copy exclusion | **Ignore Next Copy** in the menu and tray; automatically resumes after the next eligible external copy. |
| Configurable clipboard-type exclusions | Additional type identifiers in Privacy, with concealed/transient exclusions always enforced before persistence. |
| Test real clipboard representations | Dedicated named pasteboards for text, URLs, RTF, images, files, privacy controls and self-write suppression; tests never use the user's live pasteboard. |
| Regression tests around paste sequencing | Preserve the existing mixed-content tests and recheck focus/generation before synthetic paste. No destination-success claim without evidence. |
| Original improvement identified during review | Reject a capture if the pasteboard changes while it is read. Image bytes are written only after the generation is stable, preventing mixed captures and premature private image persistence. |
| Clear destructive actions | Clear History asks first; Pack membership removal and Delete Everywhere remain distinct operations. |
| Screenshot-heavy libraries | Shared library previews decode bounded frames off the main thread, use a capped cache and preserve original bytes. A 12 MP fixture checks pixel limits, eviction and late-asset retry. |

## Suggested priorities after the alpha

1. **An Everyday Pack with persistent quick shortcuts.** Make repeatedly used addresses, replies and links one action away. Validate with ordinary users before adding another organization layer; implement as a regular Pack.
2. **Typo-tolerant, entirely local search.** Add optional fuzzy matching and obvious date/type chips. Benchmark it separately from the existing indexed path and keep exact results ahead of approximate results.
3. **Preview useful transformations.** Show the result before stripping formatting, cleaning a tracking URL, or combining text. Keep the original and make transformations explicit.
4. **Private clips that stay on one device.** Enforce the rule at clip identity, including every Pack membership, so saving the same clip into another Pack cannot accidentally enable upload. This needs a migration and real sync tests before release.
5. **A small library health view.** Explain capture state, permissions, pending saves, sync delay, missing assets and recovery in one place. Prefer specific recovery actions over technical error dumps.
6. **Expand the image-heavy performance suite.** Bounded previews and cache budgets are implemented. Next measure scrolling, memory pressure, varied image formats and thousands of screenshots on the supported device matrix.

The custom keyboard, OCR, reusable Paste Queue, AI and teams remain deferred. The first test build should establish whether people trust capture, finding, saving and pasting before expanding that surface area.
