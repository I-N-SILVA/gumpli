# Privacy in this development build

Gumpli has no application analytics SDK, advertising, developer account, or developer-operated clipboard server. Optional sync uses Apple's private CloudKit services. The app does not transmit clipboard data to AI services.

Mac capture skips concealed and transient pasteboard types, respects configured app exclusions, and can be paused. It cannot identify every secret: pause capture or exclude an app when necessary. Mobile imports are explicit user actions; Gumpli does not continuously monitor other apps in the background. iOS app-switcher previews obscure library content when inactive.

SQLite records, thumbnails and images, share-inbox items, and sync staging files are stored in the application's data directory with restrictive permissions. iOS also applies Data Protection. This is not a password vault or a custom encrypted database. CloudKit transport and storage follow Apple's service protections; Gumpli does not claim a separate end-to-end encryption protocol.

Delete Everywhere removes a clip and its memberships from the active library and queues a content-free tombstone for other devices. Synced deletion completes when those devices synchronize. Expired history follows the same reconciliation path; Pack content is protected. Unreferenced images are collected after a grace period. SQLite, operating-system backups, and previously exported archives can retain historical bytes; deletion is not forensic secure erasure.

Portable archives include clip content and images and are not password encrypted. Diagnostic exports contain record counts and the operating-system version; they exclude clip payloads, titles, app names, file paths, device identifiers, and account identifiers. A diagnostic report is exported only when requested.

The user can disable sync and keep the local library. A different iCloud account pauses transfers until the user explicitly chooses to upload the local library to that account. This development build has no shared team libraries.
