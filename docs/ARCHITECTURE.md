# Gumpli architecture

`Packages/GumpliCore` owns Codable domain types, SQLite/GRDB storage, FTS5, assets, Pesty migration, portable archives, the share inbox, and CloudKit reconciliation. It contains no AppKit or UIKit dependencies. `Packages/GumpliUI` owns shared SwiftUI library screens and the original vector brand. The root executable retains the internal `Pesty` module name so upstream regression tests keep working; the application/product is Gumpli.

The Mac adapter preserves Pesty's navigation and format behavior. `MacLibraryWriter` serializes snapshots off the main actor and writes only changed entities. Its baseline advances on a committed local write or after the UI accepts a remote reload; unseen remote items are never deleted by omission. Failed writes remain visible as unsaved changes and can be retried. Shutdown flushes the writer.

## Durable model

- Clip records have stable UUIDs and retain plain, rich, HTML, image, color, source, date, and device metadata.
- Packs and memberships are separate entities. Membership positions provide ordering. Removing a Pack preserves its clips; a clip can appear in several Packs.
- Creating text while viewing a Pack commits the new clip and its membership in the same transaction. A missing or deleted destination leaves no orphan clip.
- SQLite transactions include searchable metadata and outbox changes. FULL synchronous WAL writes define the durable-save acknowledgement boundary.
- FTS rowids match entity rowids, so updating one clip does not scan the index. Search uses escaped token-prefix queries, filters, stable ordering, and bounded pages. Nonempty search includes saved clips outside History.
- Images use an asset store with filename validation and atomic file writes. New asset writes precede record commits; failures may leave harmless orphan files, never a committed record created before its bytes were written.
- Garbage collection records when an unreferenced asset is first noticed and waits five minutes before deletion. Live records and pending shares protect their assets. File removal is not a promise of forensic secure erasure.
- Shared library previews use ImageIO on a serial background actor, decoding directly from file into bounded 512 px grid and 1600 px detail frames. The decoded-image cache evicts by recency within 24 MiB; displayed frames consume additional memory. Original assets remain unchanged. Missing previews offer a retry in the detail view.

## Reconciliation

CloudKit is opt-in and requires a deliberately configured, signed build. All clients use the `GumpliLibraryV1` private zone and `GumpliEntity` record type. The wire envelope is versioned by the model and zone, not copied between applications. Large envelopes and images use CKAssets.

Logical revision counters plus an author ID provide deterministic ordering without trusting wall clocks. Clip/Pack tombstones win over stale content and retain no clipboard payload. Restoring a deleted clip creates a new identity. Membership records reconcile independently; a stale membership add cannot beat a newer removal. Concurrent text representations preserve the losing version under a deterministic recovered identity, making replay idempotent.

Outbox acknowledgements include the uploaded revision, so an older upload cannot acknowledge a newer edit. CloudKit state and system fields are durable metadata. A failed fetched batch pauses sync and clears the engine cursor so retry can perform a safe full fetch. Account identity is checked before sync starts. A different account requires explicit consent to upload the local library; no automatic cross-account merge occurs. Stopping sync prevents new application work; a request already sent to Apple may finish.

## Mobile ingestion

Only a user-triggered UIPasteControl or share sheet reads external content. Item-provider handling preserves supported representations. The share extension publishes independent atomic inbox entries in an App Group without opening the main database. The app drains them idempotently when activated. Unsupported or oversized payloads produce errors, not successful empty imports.

## Recovery and limits

Corrupt databases are not replaced with blank libraries. Import validates identities and asset paths before mutating library records, and uses an additive transaction. Existing records and tombstones win over imported archives. Archives and staging files contain clipboard data and must be handled as private user content. See README for current size limits and IMPLEMENTATION for release validation.
