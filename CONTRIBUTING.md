# Contributing to Gumpli

Gumpli is an independent MIT-licensed Pesty fork. Preserve attribution when porting code and distinguish source presence from verified behavior.

## Build and checks

Use Swift 6.1+ and macOS 14+. Full Xcode is needed for XCTest and iOS. Run:

```sh
swift build -j 4
swift run -j 4 Gumpli --checks
swift run --package-path Packages/GumpliCore -j 4 GumpliChecks
swift test --package-path Packages/GumpliCore -j 4
swift test -j 4
xcodegen generate
xcodebuild -project Gumpli.xcodeproj -scheme GumpliMobile -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
```

Generate the checked-in Xcode project from `project.yml`; do not hand-edit the pbxproj. `Config/Signing.local.xcconfig` is ignored and must contain only your own signing setup. Local builds must work without cloud credentials. Never enable capture against private user data in a test; use scratch repositories, private pasteboards, or isolated `--demo` mode.

Use transactional writes and background storage access. A durable-save acknowledgement must follow a successful transaction. Never replace damaged storage with a blank library, publish unsaved changes as synced, or automatically upload an existing library into a new iCloud account. Preserve representation data, stable identities and content-free tombstones.

For UI changes include screenshots with sample content, keyboard/accessibility notes and actual build results. For persistence or sync changes include failure/replay tests. Keep PRs in draft until the relevant validation gates in docs/IMPLEMENTATION.md pass. Do not commit signing keys, provisioning profiles, user archives, real clipboard content, or local diagnostics.
