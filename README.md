<div align="center">
<img src="iOS/Assets.xcassets/AppIcon.appiconset/Gumpli.png" width="112" alt="Gumpli gum character" />

# Gumpli
**Good stuff sticks.**

A free, open-source clipboard library for Mac, iPhone, and iPad.
</div>

Gumpli is an independent fork of [Pesty](https://github.com/momenbasel/pesty), originally created by Moamen Basel. It preserves native Mac clipboard workflows while adding a shared transactional library, many-to-many Packs, an original bubblegum identity, and an iPhone/iPad companion.

**Development alpha.** There is no production App Store release or notarized public download yet. Personal iCloud sync needs your own Apple signing configuration; local builds work offline. Mobile source and its Xcode project are included. See [implementation status](docs/IMPLEMENTATION.md) for verification and release gates.

## Run on Mac

For the packaged local alpha, open `packaging/Gumpli-0.1.0-alpha.dmg`, drag Gumpli into Applications, eject the image and launch the installed app. Quit any older running copy before updating. [Install/build guide](docs/INSTALL.md).

Requires macOS 14+ and a Swift 6.1+ toolchain. Full Xcode is required for XCTest and iOS development.

```sh
swift run -j 4 Gumpli
swift run -j 4 Gumpli --library
```

The app lives in the menu bar. Open the quick tray with Shift-Command-V, type to search, use arrow keys to select, and press Return to use a clip. Direct paste is opt-in and requires Accessibility; otherwise copy the item and press Command-V in your destination app. Current macOS versions may separately request clipboard access.

```sh
bash scripts/build_app.sh
bash scripts/build_dmg.sh
open packaging/Gumpli.app
```

The local app bundle is ad hoc signed; this is not notarization. For an isolated preview with sample data and capture disabled:

```sh
swift run -j 4 Gumpli --demo --library
```

## iPhone and iPad

Requires iOS/iPadOS 17+, full Xcode, and XcodeGen. The checked-in Xcode project is generated from `project.yml`.

```sh
brew install xcodegen
xcodegen generate
open Gumpli.xcodeproj
```

Choose the GumpliMobile scheme and an iPhone or iPad simulator. Configure your own registered identifiers and App Group for sharing on a physical device. [Signing and sync setup](docs/SIGNING.md).

On mobile, save deliberately using **Import Clipboard** (Apple's paste control) or **Save to Gumpli** in a share sheet. The app does not capture everything copied while other apps run in the background. No custom keyboard is required or included.

## What works

- Native Mac tray, keyboard navigation, quick paste, rich content, previews, editing, conversions, and drag out inherited from Pesty.
- A separate resizable library with indexed, paginated search and type, source, date, and device filters.
- Packs with shared clip identities, colors, ordering, and membership removal. Delete Everywhere explicitly removes a clip from every Pack.
- SQLite/GRDB storage, atomic mutations, durable sync outbox, replay-safe tombstones, and recoverable concurrent text edits.
- Optional private CloudKit sync through the same shared implementation on all platforms, gated on signing configuration.
- A native phone/tablet shell, explicit import, durable share-extension inbox, local browsing, copy, and sharing.
- Additive Pesty import, portable Gumpli archive export/restore, and content-free diagnostic exports.
- Pause capture, Ignore Next Copy, excluded apps, and additional ignored clipboard types. Protected concealed/transient types are always excluded.

Default History retention is 30 days; Forever has no hidden item cap. Pack content is protected. File references point at files on their original device; they do not imply that a file has transferred to another device.

## Verify

```sh
swift build -j 4
swift run -j 4 Gumpli --checks
swift run --package-path Packages/GumpliCore -j 4 GumpliChecks
swift run --package-path Packages/GumpliCore -j 4 GumpliChecks --benchmark
# With full Xcode selected:
swift test -j 4
swift test --package-path Packages/GumpliCore -j 4
xcodebuild -project Gumpli.xcodeproj -scheme GumpliMobile -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

The executable checks work with Command Line Tools and exercise real SQLite databases, imports, cross-process persistence, conflict reconciliation, and Mac adapter behavior. XCTest suites remain in place for full-Xcode CI.

## Privacy and portability

No application analytics SDK, Gumpli account, or developer-run clipboard server. Capture exclusions apply before local persistence. Sync is optional and uses Apple's private CloudKit database. Local storage uses restrictive permissions and iOS Data Protection; it is not a separately encrypted vault, and Gumpli does not claim custom end-to-end encryption.

Archives are JSON-based `.gumpli` files containing clips and embedded images, capped at 100 MB in this version. They are not password encrypted. Mobile imports are capped at 25 MB per provider and 20 providers per action. Imports leave the source unchanged, preserve distinct identities, report missing assets, and do not overwrite existing clips or resurrect tombstones.

The database lives in `~/Library/Application Support/Gumpli` on direct Mac builds. Development preferences use `dev.gumpli.preferences`. `GUMPLI_DATA_DIR` overrides the data location for isolated development. Demo and executable checks use separate data and preference locations.

## Roadmap and acknowledgements

The free core includes personal sync. Custom keyboards, OCR, reusable Paste Queue, AI, team services, and extensions are deferred. The product name is provisional pending formal brand availability checks.

[Testing guide](docs/TESTING.md) · [Onboarding journeys](docs/ONBOARDING.md) · [Reference research and suggestions](docs/INSPIRATION.md) · [Architecture](docs/ARCHITECTURE.md) · [Privacy](docs/PRIVACY.md) · [Release gates](docs/IMPLEMENTATION.md) · [Contributing](CONTRIBUTING.md) · [Third-party notices](THIRD_PARTY_NOTICES.md)

MIT licensed. Original Pesty copyright and permission notice are preserved in [LICENSE](LICENSE). Mobile provider and pasteboard handling adapts selected MIT-licensed patterns from [alvst/pesty](https://github.com/alvst/pesty), not its entire application. GRDB is MIT licensed. Gumpli is independent of Paste and Pesty's maintainers.
