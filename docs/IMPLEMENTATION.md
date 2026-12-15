# Implementation and release status

Gumpli is an implementation alpha, not a completed public launch. The product roadmap's interviews, external beta, brand clearance, production signing, and physical-device acceptance require work outside this checkout. No test result below substitutes for those gates.

## Implemented

- Fork lineage and MIT attribution; independent identifiers, local data and preferences.
- Shared native core with GRDB/SQLite transactions, FTS5 and paginated/filterable search.
- Clip/Pack/membership entities, Pack protection, explicit Delete Everywhere, and logical revisions.
- Durable sync outbox, conflict recovery, tombstones, account-change consent and shared CKSyncEngine coordinator.
- Additive Pesty import, archive export/restore, private diagnostic exports and share inbox.
- Native Mac tray and separate library, bubblegum palette and original vector mascot/icon, onboarding and disabled-by-default sound/direct paste.
- Mac paste focus rechecks and shortcut registration recovery without reusing invalid Carbon references.
- Explicit sample-preview status and an isolated relaunch into the real library; visible capture/pause/save/permission status in the library.
- Short card hover/press feedback, detail transitions, completion banners and a one-shot mascot response, with reduced-motion alternatives.
- iPhone/iPad shell, clipboard import control, native copy/share, settings, archive handling and share-extension source.
- Generated Xcode project and CI covering core checks, Mac checks, XCTest and mobile/extension compilation.
- Styled drag-install DMG, transparent-corner Mac icons and separate opaque iOS artwork from one vector master, with dimension/alpha/nonblank rendering checks.
- Three-step Mac onboarding with explicit capture start and a durable first-copy milestone; mobile introduction covers explicit import, sharing, privacy and retention. Getting Started can be replayed on each platform.

## Local verification, 14–15 December 2026

Host: Mac16,12; 10 CPU cores; 24 GiB RAM. These measurements are for this development host, not the planned M1/older-iPhone/iPad acceptance matrix.

- Shared core builds using the installed Command Line Tools.
- 22 core integration scenarios passed, including forced termination, FTS filters, multi-Pack identity, retention, deletion replay, concurrent edits, outbox acknowledgement, transactional rollback, rich representations, archive recovery, migration, corrupt database preservation, asset cleanup, metadata-first capture privacy, atomic creation in a Pack and bounded image previews.
- A 50,000-text-clip fixture seeded in 34.99 seconds. First-page FTS search p95: 49.03 ms over 40 queries, debug build. This meets the search target on this host only.
- 16 Mac adapter checks passed: identity, membership removal, global deletion, undo, mixed-content ordering, tray geometry, corruption handling, and real named-pasteboard capture of text, links, RTF, images and file lists. Privacy, pause, own-write suppression, Ignore Next Copy, capture-status lifecycle and the bounded preview-exit handoff are covered without touching the user's general pasteboard.
- Investigated a missing-capture report: the running process used `--demo`, intentionally disabling monitoring. In normal mode, a synthetic TextEdit copy appeared in the open library without reopening it. The preview now explains its mode and offers Use My Clipboard; samples are never merged into real history.
- The Mac executable and local ad hoc app bundle build successfully.
- A generated DMG was verified, mounted read-only, checked for Applications-link/layout metadata and copied to a temporary Applications folder. The copied app's strict signature check and all 16 Mac executable checks passed. A real Finder drag installation and live first-run accessibility review remain manual acceptance items.
- [Full-Xcode CI at 2e5f330](https://github.com/I-N-SILVA/gumpli/actions/runs/49208165508) passed 39 upstream Mac XCTest cases, one shared XCTest, two companion tests on an iPhone simulator, and iOS app/share-extension compilation. The local toolchain lacks XCTest and iOS SDKs.
- A synthetic 12-megapixel image produced 512 px and 1600 px previews in 0.28 seconds combined on this host. Checks verify aspect ratio, decoded pixel bounds, unchanged originals, missing/corrupt assets, late-arrival retry and cache eviction within its configured budget. This is a focused regression fixture, not a full image-heavy library benchmark.

## Remaining launch gates

- Physical-device test matrix; keep full-Xcode CI green for Mac, shared packages, mobile and extension.
- Verify production and Developer ID CloudKit entitlements with the owner's Apple team.
- Verify offline reconnect, account switching, quota errors, interrupted assets and concurrent edits against real CloudKit, not just the local reconciliation model.
- Measure tray warm-invocation p95 and eligible-copy capture p95 on named baseline hardware.
- Check VoiceOver, Dynamic Type, reduced motion, full-screen Spaces, multi-monitor docking and long-running shortcut behavior manually.
- Validate staged retention changes, cross-device deletion and archive recovery with real user-sized libraries.
- Five discovery interviews, followed by 10/30/100-person beta cohorts and at least 80% unassisted completion of the three product tasks.
- Name/domain/trademark clearance, final store assets, privacy review, signed/notarized Mac distribution and App Store review.

## Deliberately deferred

Custom keyboard, OCR, semantic search, reusable Paste Queue, AI, shared team services, extensions/MCP, Windows and Android. Personal sync and the core remain free. The first paid-service candidate is team collaboration, subject to demand validation.
