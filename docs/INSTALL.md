# Install Gumpli on Mac

1. Quit any running Gumpli copy before updating.
2. Open `Gumpli-0.1.0-alpha.dmg`.
3. Drag **Gumpli** onto **Applications**.
4. Eject the mounted Gumpli volume, then open Gumpli from Applications.

The current local build targets Apple Silicon and macOS 14+. It is ad hoc signed and has no Developer ID notarization ticket. It is intended for local alpha testing. Public distribution that passes standard downloaded-app trust checks needs the owner's Developer ID and notarization credentials. Do not disable Gatekeeper to distribute this build.

Your library is kept separately in `~/Library/Application Support/Gumpli`; replacing the application bundle does not replace it. Export an archive before moving an important library between builds. Getting Started can be reopened from Gumpli's application menu or the library's question-mark button.

## Build the installer

```sh
BUILD=3 bash scripts/build_app.sh
bash scripts/build_dmg.sh
.build/dmg-tools/bin/python scripts/verify_dmg.py packaging/Gumpli-0.1.0-alpha.dmg
```

Python 3.11+ is needed only by the packaging tools. The script uses an isolated `.build/dmg-tools` environment with pinned `ds-store` and `mac-alias` dependencies. It creates a read-only compressed image with a validated app, Applications link, Retina background, custom volume icon and explicit Finder layout. It does not automate Finder or install the app globally.

`DMG_PATH` chooses another output filename. `CONFIGURATION=release` enables optimization, and `UNIVERSAL=1` builds both Apple Silicon and Intel when the toolchain supports them. The local default build includes only the host architecture.

For public releases, `scripts/release_build.sh` builds the universal app, signs/notarizes it using explicit owner credentials, uses the same installer layout, then signs/notarizes the DMG. See SIGNING.md. No official identity or key is embedded in source.

## Verification

Before handing over an installer, verify the image checksum, mount it read-only, inspect the Applications link and Finder metadata, copy the app into a temporary Applications folder, verify its signature, and run the copied executable's `--checks` mode. Test a real drag install and the first-run guide on the supported Mac matrix before public launch.

The icon master is `Packages/GumpliUI/Sources/GumpliUI/GumpliAppIcon.swift`, using the shared mascot geometry. `scripts/make_icon.sh` regenerates native Mac size variants and the opaque iOS icon. The generator rejects wrong dimensions, opaque desktop corners, transparent mobile artwork and blank opaque renders.
