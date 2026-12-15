import Foundation
import GRDB

public struct LibrarySnapshot: Codable, Equatable, Sendable {
    public var clips: [ClipRecord]
    public var packs: [PackRecord]
    public var memberships: [PackMembership]
    public var retention: RetentionPolicy
    public init(clips: [ClipRecord] = [], packs: [PackRecord] = [], memberships: [PackMembership] = [],
                retention: RetentionPolicy = .init()) {
        self.clips = clips; self.packs = packs; self.memberships = memberships; self.retention = retention
    }
}

/// Thread-safe, synchronous storage primitives. UI callers use a background task or
/// serial adapter; each public mutation is a committed SQLite transaction on return.
public final class LibraryRepository: @unchecked Sendable {
    private let database: DatabasePool
    public let assets: AssetStore
    public let directory: URL
    public let deviceID: String

    public init(directory: URL, deviceID: String? = nil) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        assets = try AssetStore(directory: directory.appendingPathComponent("images", isDirectory: true))
        var configuration = Configuration()
        configuration.busyMode = .timeout(5)
        configuration.prepareDatabase { db in
            try db.execute(sql: "PRAGMA synchronous = FULL")
            try db.execute(sql: "PRAGMA secure_delete = ON")
        }
        let url = directory.appendingPathComponent("library.sqlite")
        database = try DatabasePool(path: url.path, configuration: configuration)
        var migrator = DatabaseMigrator()
        migrator.registerMigration("gumpli-v1") { db in
            try db.execute(sql: """
                CREATE TABLE metadata (key TEXT PRIMARY KEY NOT NULL, value BLOB NOT NULL);
                CREATE TABLE entities (
                    name TEXT PRIMARY KEY NOT NULL, kind TEXT NOT NULL, envelope BLOB NOT NULL,
                    counter INTEGER NOT NULL, author TEXT NOT NULL, deleted INTEGER NOT NULL,
                    clipID TEXT, packID TEXT, type TEXT, source TEXT, device TEXT,
                    created REAL NOT NULL DEFAULT 0, position REAL NOT NULL DEFAULT 0,
                    inHistory INTEGER NOT NULL DEFAULT 0
                );
                CREATE INDEX entity_kind ON entities(kind, deleted, created DESC);
                CREATE INDEX entity_revision ON entities(counter DESC);
                CREATE INDEX member_pack ON entities(packID, kind, deleted, position);
                CREATE INDEX member_clip ON entities(clipID, kind, deleted);
                CREATE TABLE outbox (name TEXT PRIMARY KEY NOT NULL, counter INTEGER NOT NULL, author TEXT NOT NULL);
                CREATE VIRTUAL TABLE clipSearch USING fts5(id UNINDEXED, content, tokenize = 'unicode61 remove_diacritics 2');
                """)
        }
        migrator.registerMigration("gumpli-index-rowids-v2") { db in
            try db.execute(sql:"DELETE FROM clipSearch")
            for row in try Row.fetchAll(db,sql:"SELECT rowid, name, envelope FROM entities WHERE kind='clip' AND deleted=0") {
                let data:Data=row["envelope"]
                if let payload=try CanonicalJSON.decode(SyncEnvelope.self,from:data).payload {
                    let clip=try CanonicalJSON.decode(ClipRecord.self,from:payload)
                    let rowID:Int64=row["rowid"],name:String=row["name"]
                    try db.execute(sql:"INSERT INTO clipSearch(rowid,id,content) VALUES (?,?,?)",arguments:[rowID,name,clip.searchableText])
                }
            }
            try db.execute(sql:"CREATE TABLE assetGarbage (name TEXT PRIMARY KEY NOT NULL, noticed REAL NOT NULL)")
        }
        try migrator.migrate(database)
        self.deviceID = try database.write { db in
            if let deviceID { return deviceID }
            if let stored = try String.fetchOne(db, sql: "SELECT value FROM metadata WHERE key = 'deviceID'") { return stored }
            let value = UUID().uuidString
            try db.execute(sql: "INSERT INTO metadata VALUES ('deviceID', ?)", arguments: [value])
            return value
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: url.path)
        #endif
    }

    public static func name(_ kind: EntityKind, _ id: String) -> String { kind.rawValue + "_" + id }
    public func metadata(_ key: String) throws -> Data? {
        try database.read { try Data.fetchOne($0, sql: "SELECT value FROM metadata WHERE key = ?", arguments: [key]) }
    }
    public func setMetadata(_ key: String, value: Data?) throws {
        try database.write { db in
            if let value { try db.execute(sql: "INSERT OR REPLACE INTO metadata VALUES (?, ?)", arguments: [key, value]) }
            else { try db.execute(sql: "DELETE FROM metadata WHERE key = ?", arguments: [key]) }
        }
    }
    public func resetCloudBookkeeping() throws {
        try database.write { db in
            try db.execute(sql: "DELETE FROM metadata WHERE key = 'cloud-engine-state' OR key LIKE 'cloud-record:%'")
        }
    }
    public func envelope(named name: String) throws -> SyncEnvelope? {
        try database.read { try readEnvelope(name, in: $0) }
    }
    private func readEnvelope(_ name: String, in db: Database) throws -> SyncEnvelope? {
        guard let data = try Data.fetchOne(db, sql: "SELECT envelope FROM entities WHERE name = ?", arguments: [name]) else { return nil }
        return try CanonicalJSON.decode(SyncEnvelope.self, from: data)
    }
    private func nextRevision(in db: Database) throws -> Revision {
        let counter = try Int64.fetchOne(db, sql: "SELECT COALESCE(MAX(counter), 0) FROM entities") ?? 0
        return Revision(counter: counter + 1, author: deviceID)
    }

    @discardableResult
    public func saveClip(_ clip: ClipRecord, inPack packID: UUID? = nil) throws -> SyncEnvelope {
        try database.write { db in
            if let packID {
                guard let pack = try readEnvelope(Self.name(.pack, packID.uuidString), in: db), !pack.deleted else {
                    throw LibraryFailure.deletedItem
                }
            }
            let envelope = try save(clip, kind: .clip, id: clip.id.uuidString, in: db)
            if let packID {
                let membership = PackMembership(packID: packID, clipID: clip.id, position: -clip.createdAt.timeIntervalSince1970)
                _ = try save(membership, kind: .membership, id: membership.id, in: db)
            }
            return envelope
        }
    }
    @discardableResult
    public func savePack(_ pack: PackRecord) throws -> SyncEnvelope {
        guard !pack.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw LibraryFailure.unavailable("Give this Pack a name.")
        }
        return try database.write { try save(pack, kind: .pack, id: pack.id.uuidString, in: $0) }
    }
    @discardableResult
    public func saveMembership(_ membership: PackMembership) throws -> SyncEnvelope {
        try database.write { db in
            guard let pack = try readEnvelope(Self.name(.pack, membership.packID.uuidString), in: db), !pack.deleted,
                  let clip = try readEnvelope(Self.name(.clip, membership.clipID.uuidString), in: db), !clip.deleted else {
                throw LibraryFailure.deletedItem
            }
            return try save(membership, kind: .membership, id: membership.id, in: db)
        }
    }
    public func removeMembership(packID: UUID, clipID: UUID) throws {
        try database.write { db in
            try tombstone(Self.name(.membership, packID.uuidString + "_" + clipID.uuidString), in: db)
            try keepInHistory(clipID,in:db)
        }
    }
    public func deleteClip(_ id: UUID) throws {
        try database.write { db in
            try tombstone(Self.name(.clip, id.uuidString), in: db)
            for name in try String.fetchAll(db, sql: "SELECT name FROM entities WHERE kind = 'membership' AND clipID = ? AND deleted = 0", arguments: [id.uuidString]) {
                try tombstone(name, in: db)
            }
        }
    }
    public func deletePack(_ id: UUID) throws {
        try database.write { db in
            let clipIDs=try String.fetchAll(db,sql:"SELECT clipID FROM entities WHERE kind='membership' AND packID=? AND deleted=0",arguments:[id.uuidString])
            try tombstone(Self.name(.pack, id.uuidString), in: db)
            for name in try String.fetchAll(db, sql: "SELECT name FROM entities WHERE kind = 'membership' AND packID = ? AND deleted = 0", arguments: [id.uuidString]) {
                try tombstone(name, in: db)
            }
            for id in clipIDs.compactMap(UUID.init(uuidString:)) {try keepInHistory(id,in:db)}
        }
    }
    private func keepInHistory(_ id:UUID,in db:Database) throws {
        guard let envelope=try readEnvelope(Self.name(.clip,id.uuidString),in:db),!envelope.deleted,
              let payload=envelope.payload else{return}
        var clip=try CanonicalJSON.decode(ClipRecord.self,from:payload)
        if !clip.inHistory {clip.inHistory=true;_ = try save(clip,kind:.clip,id:id.uuidString,in:db)}
    }
    public func moveMembership(packID:UUID,clipID:UUID,by delta:Int) throws {
        try database.write { db in
            var members=try Data.fetchAll(db,sql:"SELECT envelope FROM entities WHERE kind='membership' AND packID=? AND deleted=0 ORDER BY position,name",arguments:[packID.uuidString]).compactMap {data in
                try CanonicalJSON.decode(SyncEnvelope.self,from:data).payload.map {try CanonicalJSON.decode(PackMembership.self,from:$0)}
            }
            guard let index=members.firstIndex(where:{$0.clipID==clipID}) else{return}
            let target=max(0,min(members.count-1,index+delta))
            guard target != index else{return}
            let member=members.remove(at:index);members.insert(member,at:target)
            for (position,var member) in members.enumerated() {
                member.position=Double(position);_ = try save(member,kind:.membership,id:member.id,in:db)
            }
        }
    }
    public func retention() throws -> RetentionPolicy {
        try database.read { db in
            guard let data = try readEnvelope("retention_policy", in: db)?.payload else { return .init() }
            return try CanonicalJSON.decode(RetentionPolicy.self, from: data)
        }
    }
    public func setRetention(_ policy: RetentionPolicy) throws {
        _ = try database.write { try save(policy, kind: .retention, id: "policy", in: $0) }
    }

    private func save<T: Encodable>(_ value: T, kind: EntityKind, id: String, in db: Database) throws -> SyncEnvelope {
        let name = Self.name(kind, id)
        let old = try readEnvelope(name, in: db)
        if old?.deleted == true, kind == .clip || kind == .pack { throw LibraryFailure.deletedItem }
        let payload = try CanonicalJSON.encode(value)
        if let old, !old.deleted, old.payload == payload { return old }
        let envelope = SyncEnvelope(name: name, kind: kind, revision: try nextRevision(in: db),
                                    parent: old?.revision, payload: payload)
        try write(envelope, pending: true, in: db)
        return envelope
    }
    private func tombstone(_ name: String, in db: Database) throws {
        guard var envelope = try readEnvelope(name, in: db), !envelope.deleted else { return }
        envelope.parent = envelope.revision; envelope.revision = try nextRevision(in: db)
        envelope.modifiedAt = .now; envelope.deleted = true; envelope.payload = nil
        try write(envelope, pending: true, in: db)
    }

    private func write(_ envelope: SyncEnvelope, pending: Bool, in db: Database) throws {
        var clipID: String?, packID: String?, type: String?, source: String?, device: String?
        var created: Double = 0, position: Double = 0, inHistory = false
        var searchText: String?
        if !envelope.deleted, let payload = envelope.payload {
            switch envelope.kind {
            case .clip:
                let clip = try CanonicalJSON.decode(ClipRecord.self, from: payload)
                guard envelope.name == Self.name(.clip, clip.id.uuidString) else { throw LibraryFailure.invalidArchive("Clip identity mismatch.") }
                if let name = clip.imageFileName { try AssetStore.validate(name) }
                clipID = clip.id.uuidString; type = clip.type.rawValue; source = clip.sourceBundleID
                device = clip.deviceID; created = clip.createdAt.timeIntervalSince1970
                inHistory = clip.inHistory; searchText = clip.searchableText
            case .pack:
                let pack = try CanonicalJSON.decode(PackRecord.self, from: payload)
                guard envelope.name == Self.name(.pack, pack.id.uuidString) else { throw LibraryFailure.invalidArchive("Pack identity mismatch.") }
                packID = pack.id.uuidString; position = pack.position
            case .membership:
                let member = try CanonicalJSON.decode(PackMembership.self, from: payload)
                guard envelope.name == Self.name(.membership, member.id) else { throw LibraryFailure.invalidArchive("Membership identity mismatch.") }
                packID = member.packID.uuidString; clipID = member.clipID.uuidString; position = member.position
            case .retention:
                _ = try CanonicalJSON.decode(RetentionPolicy.self, from: payload)
            }
        }
        try db.execute(sql: """
            INSERT INTO entities(name, kind, envelope, counter, author, deleted, clipID, packID, type, source, device, created, position, inHistory)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(name) DO UPDATE SET envelope=excluded.envelope, counter=excluded.counter,
              author=excluded.author, deleted=excluded.deleted, clipID=excluded.clipID, packID=excluded.packID,
              type=excluded.type, source=excluded.source, device=excluded.device, created=excluded.created,
              position=excluded.position, inHistory=excluded.inHistory
            """, arguments: [envelope.name, envelope.kind.rawValue, try CanonicalJSON.encode(envelope),
                              envelope.revision.counter, envelope.revision.author, envelope.deleted,
                              clipID, packID, type, source, device, created, position, inHistory])
        if envelope.kind == .clip {
            let rowID=try Int64.fetchOne(db,sql:"SELECT rowid FROM entities WHERE name=?",arguments:[envelope.name])!
            try db.execute(sql: "DELETE FROM clipSearch WHERE rowid = ?", arguments: [rowID])
            if let searchText { try db.execute(sql: "INSERT INTO clipSearch(rowid,id,content) VALUES (?, ?, ?)", arguments: [rowID,envelope.name,searchText]) }
        }
        if pending {
            try db.execute(sql: "INSERT OR REPLACE INTO outbox VALUES (?, ?, ?)",
                           arguments: [envelope.name, envelope.revision.counter, envelope.revision.author])
        }
    }

    public func search(_ query: LibraryQuery) throws -> [ClipRecord] {
        try database.read { db in
            var sql = "SELECT e.envelope FROM entities e "
            var conditions = ["e.kind = 'clip'", "e.deleted = 0"]
            var arguments = StatementArguments()
            let tokens = query.text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            if !tokens.isEmpty {
                sql += "JOIN clipSearch f ON f.rowid = e.rowid "
                conditions.append("clipSearch MATCH ?")
                arguments += [tokens.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"*" }.joined(separator: " AND ")]
            }
            if let packID = query.packID {
                sql += "JOIN entities m ON m.clipID = e.clipID AND m.kind = 'membership' AND m.deleted = 0 "
                conditions.append("m.packID = ?"); arguments += [packID.uuidString]
            } else if query.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { conditions.append("e.inHistory = 1") }
            if let type = query.type { conditions.append("e.type = ?"); arguments += [type.rawValue] }
            if let source = query.sourceBundleID { conditions.append("e.source = ?"); arguments += [source] }
            if let device = query.deviceID { conditions.append("e.device = ?"); arguments += [device] }
            if let since = query.since { conditions.append("e.created >= ?"); arguments += [since.timeIntervalSince1970] }
            if let until = query.until { conditions.append("e.created < ?"); arguments += [until.timeIntervalSince1970] }
            sql += "WHERE " + conditions.joined(separator: " AND ")
            sql += query.packID == nil ? " ORDER BY e.created DESC, e.name" : " ORDER BY m.position, e.created DESC, e.name"
            sql += " LIMIT ? OFFSET ?"; arguments += [min(500, max(1, query.limit)), max(0, query.offset)]
            return try Data.fetchAll(db, sql: sql, arguments: arguments).compactMap {
                try CanonicalJSON.decode(SyncEnvelope.self, from: $0).payload.map { try CanonicalJSON.decode(ClipRecord.self, from: $0) }
            }
        }
    }
    public func packs() throws -> [PackRecord] {
        try database.read { db in
            try Data.fetchAll(db, sql: "SELECT envelope FROM entities WHERE kind='pack' AND deleted=0 ORDER BY position, name").compactMap {
                try CanonicalJSON.decode(SyncEnvelope.self, from: $0).payload.map { try CanonicalJSON.decode(PackRecord.self, from: $0) }
            }
        }
    }
    public func facets() throws -> (sources: [LibraryFacet], devices: [LibraryFacet]) {
        try database.read { db in
            func values(column: String, label: (ClipRecord) -> String) throws -> [LibraryFacet] {
                let rows = try Row.fetchAll(db, sql: "SELECT \(column) AS id, envelope FROM entities WHERE kind='clip' AND deleted=0 AND \(column) IS NOT NULL AND \(column) != '' GROUP BY \(column) LIMIT 200")
                return try rows.compactMap { row in
                    let data: Data = row["envelope"]
                    guard let payload = try CanonicalJSON.decode(SyncEnvelope.self,from:data).payload else { return nil }
                    let clip = try CanonicalJSON.decode(ClipRecord.self,from:payload)
                    return LibraryFacet(id:row["id"],label:label(clip))
                }.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending }
            }
            return (try values(column:"source",label: { $0.sourceAppName ?? $0.sourceBundleID ?? "Unknown app" }),
                    try values(column:"device",label: { $0.deviceName.isEmpty ? "Other device" : $0.deviceName }))
        }
    }
    public func renameClip(_ id: UUID, to title: String) throws {
        try database.write { db in
            guard let envelope = try readEnvelope(Self.name(.clip,id.uuidString),in:db), !envelope.deleted,
                  let data = envelope.payload else { throw LibraryFailure.deletedItem }
            var clip = try CanonicalJSON.decode(ClipRecord.self,from:data)
            clip.customTitle = title
            _ = try save(clip,kind:.clip,id:id.uuidString,in:db)
        }
    }

    public func snapshot() throws -> LibrarySnapshot {
        try database.read { db in
            var result = LibrarySnapshot()
            for data in try Data.fetchAll(db, sql: "SELECT envelope FROM entities WHERE deleted = 0 ORDER BY position, created DESC, name") {
                let envelope = try CanonicalJSON.decode(SyncEnvelope.self, from: data)
                guard let payload = envelope.payload else { continue }
                switch envelope.kind {
                case .clip: result.clips.append(try CanonicalJSON.decode(ClipRecord.self, from: payload))
                case .pack: result.packs.append(try CanonicalJSON.decode(PackRecord.self, from: payload))
                case .membership: result.memberships.append(try CanonicalJSON.decode(PackMembership.self, from: payload))
                case .retention: result.retention = try CanonicalJSON.decode(RetentionPolicy.self, from: payload)
                }
            }
            return result
        }
    }
    public func pendingChanges(limit: Int = 200) throws -> [SyncEnvelope] {
        try database.read { db in
            try Data.fetchAll(db, sql: "SELECT e.envelope FROM entities e JOIN outbox o ON o.name = e.name ORDER BY o.counter LIMIT ?",
                              arguments: [limit]).map { try CanonicalJSON.decode(SyncEnvelope.self, from: $0) }
        }
    }
    public func acknowledge(_ envelopes: [SyncEnvelope]) throws {
        try database.write { db in
            for e in envelopes {
                try db.execute(sql: "DELETE FROM outbox WHERE name = ? AND counter = ? AND author = ?",
                               arguments: [e.name, e.revision.counter, e.revision.author])
            }
        }
    }
    public func enqueueAll() throws {
        try database.write { try $0.execute(sql: "INSERT OR REPLACE INTO outbox SELECT name, counter, author FROM entities") }
    }

    /// A transaction can be replayed safely. Tombstones are content-free and
    /// retained so a long-offline device cannot resurrect a deleted clip.
    public func merge(_ incoming: [SyncEnvelope]) throws {
        try database.write { db in
            for remote in incoming {
                guard remote.revision.counter > 0, remote.name.hasPrefix(remote.kind.rawValue + "_") else {
                    throw LibraryFailure.invalidArchive("Invalid sync identity.")
                }
                guard let local = try readEnvelope(remote.name, in: db) else {
                    try write(remote, pending: false, in: db); continue
                }
                guard remote != local else { continue }
                if (local.kind == .clip || local.kind == .pack), local.deleted, !remote.deleted { continue }
                if remote.deleted, !local.deleted {
                    try write(remote, pending: false, in: db)
                    try db.execute(sql: "DELETE FROM outbox WHERE name = ?", arguments: [remote.name])
                    continue
                }
                let winner = max(local.revision, remote.revision) == remote.revision ? remote : local
                let loser = winner == remote ? local : remote
                if local.kind == .clip, !local.deleted, !remote.deleted,
                   local.revision.author != remote.revision.author,
                   remote.parent != local.revision, local.parent != remote.revision,
                   let losingPayload = loser.payload, let winningPayload = winner.payload,
                   var losingClip = try? CanonicalJSON.decode(ClipRecord.self, from: losingPayload),
                   let winningClip = try? CanonicalJSON.decode(ClipRecord.self, from: winningPayload),
                   losingClip.text != winningClip.text || losingClip.rtfData != winningClip.rtfData || losingClip.htmlData != winningClip.htmlData {
                    losingClip.id = StableID.uuid("conflict:" + loser.name + ":" + String(loser.revision.counter) + ":" + loser.revision.author)
                    losingClip.customTitle = "Recovered version · " + losingClip.title
                    losingClip.inHistory = true
                    if try readEnvelope(Self.name(.clip, losingClip.id.uuidString), in: db) == nil {
                        _ = try save(losingClip, kind: .clip, id: losingClip.id.uuidString, in: db)
                    }
                }
                if winner == remote {
                    try write(remote, pending: false, in: db)
                    try db.execute(sql: "DELETE FROM outbox WHERE name = ? AND counter <= ?", arguments: [remote.name, remote.revision.counter])
                }
            }
        }
    }

    public func retentionCandidates(_ policy: RetentionPolicy, now: Date = .now) throws -> [ClipRecord] {
        let snapshot = try snapshot()
        let protected = Set(snapshot.memberships.filter { member in snapshot.packs.contains { $0.id == member.packID } }.map(\.clipID))
        let history = snapshot.clips.filter(\.inHistory).sorted { $0.createdAt > $1.createdAt }
        return history.enumerated().compactMap { index, clip in
            guard !protected.contains(clip.id) else { return nil }
            let tooOld = policy.days > 0 && clip.createdAt < now.addingTimeInterval(-Double(policy.days) * 86_400)
            let tooMany = policy.count.map { index >= $0 } ?? false
            return tooOld || tooMany ? clip : nil
        }
    }
    public func applyRetention(_ policy: RetentionPolicy, now: Date = .now) throws -> Int {
        let candidates = try retentionCandidates(policy, now: now)
        // Recheck Pack protection in the write transaction: a save into a Pack
        // between preview and commit must not allow retention to erase the clip.
        return try database.write { db in
            var removed = 0
            _ = try save(policy, kind: .retention, id: "policy", in: db)
            for clip in candidates {
                let count = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM entities m JOIN entities p ON p.packID=m.packID AND p.kind='pack' AND p.deleted=0 WHERE m.kind='membership' AND m.deleted=0 AND m.clipID=?", arguments: [clip.id.uuidString]) ?? 0
                if count == 0 { try tombstone(Self.name(.clip, clip.id.uuidString), in: db); removed += 1 }
            }
            return removed
        }
    }

    /// Only changed entities are written. `previous` is the adapter's last
    /// published state, so unseen remote records are never deleted by omission.
    public func applyLocalSnapshot(_ next: LibrarySnapshot, previous: LibrarySnapshot) throws {
        try database.write { db in
            let oldClips = Dictionary(uniqueKeysWithValues: previous.clips.map { ($0.id, $0) })
            let newClips = Dictionary(uniqueKeysWithValues: next.clips.map { ($0.id, $0) })
            for clip in next.clips where oldClips[clip.id] != clip { _ = try save(clip, kind: .clip, id: clip.id.uuidString, in: db) }
            for clip in previous.clips where newClips[clip.id] == nil { try tombstone(Self.name(.clip, clip.id.uuidString), in: db) }
            let oldPacks = Dictionary(uniqueKeysWithValues: previous.packs.map { ($0.id, $0) })
            let newPackIDs = Set(next.packs.map(\.id))
            for pack in next.packs where oldPacks[pack.id] != pack { _ = try save(pack, kind: .pack, id: pack.id.uuidString, in: db) }
            for pack in previous.packs where !newPackIDs.contains(pack.id) { try tombstone(Self.name(.pack, pack.id.uuidString), in: db) }
            let oldMembers = Dictionary(uniqueKeysWithValues: previous.memberships.map { ($0.id, $0) })
            let newMemberIDs = Set(next.memberships.map(\.id))
            for member in next.memberships where oldMembers[member.id] != member {
                _ = try save(member, kind: .membership, id: member.id, in: db)
            }
            for member in previous.memberships where !newMemberIDs.contains(member.id) {
                try tombstone(Self.name(.membership, member.id), in: db)
            }
            if next.retention != previous.retention { _ = try save(next.retention, kind: .retention, id: "policy", in: db) }
        }
    }

    /// Import is additive and idempotent. Existing records, including tombstones,
    /// are never overwritten by a backup or a third-party library.
    public func importSnapshot(_ snapshot: LibrarySnapshot, restoreRetentionIfEmpty:Bool = false) throws -> Int {
        try database.write { db in
            var imported = 0
            let initiallyEmpty=(try Int.fetchOne(db,sql:"SELECT COUNT(*) FROM entities WHERE kind='clip' AND deleted=0") ?? 0)==0
            if restoreRetentionIfEmpty,initiallyEmpty,try readEnvelope("retention_policy",in:db)==nil {
                _ = try save(snapshot.retention,kind:.retention,id:"policy",in:db)
            }
            for clip in snapshot.clips {
                if try readEnvelope(Self.name(.clip, clip.id.uuidString), in: db) == nil {
                    _ = try save(clip, kind: .clip, id: clip.id.uuidString, in: db); imported += 1
                }
            }
            for pack in snapshot.packs {
                if try readEnvelope(Self.name(.pack, pack.id.uuidString), in: db) == nil {
                    _ = try save(pack, kind: .pack, id: pack.id.uuidString, in: db)
                }
            }
            for member in snapshot.memberships {
                if try readEnvelope(Self.name(.membership, member.id), in: db) == nil,
                   let clip = try readEnvelope(Self.name(.clip, member.clipID.uuidString), in: db), !clip.deleted,
                   let pack = try readEnvelope(Self.name(.pack, member.packID.uuidString), in: db), !pack.deleted {
                    _ = try save(member, kind: .membership, id: member.id, in: db)
                }
            }
            return imported
        }
    }
    public func exportDiagnostics(to url: URL) throws {
        let counts = try database.read { db in
            ["clips":try Int.fetchOne(db,sql:"SELECT COUNT(*) FROM entities WHERE kind='clip' AND deleted=0") ?? 0,
             "packs":try Int.fetchOne(db,sql:"SELECT COUNT(*) FROM entities WHERE kind='pack' AND deleted=0") ?? 0,
             "pendingChanges":try Int.fetchOne(db,sql:"SELECT COUNT(*) FROM outbox") ?? 0]
        }
        let report: [String:Any] = ["format":"Gumpli diagnostics", "version":1, "counts":counts,
                                    "system":ProcessInfo.processInfo.operatingSystemVersionString]
        try JSONSerialization.data(withJSONObject:report,options:[.prettyPrinted,.sortedKeys]).write(to:url,options:.atomic)
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:url.path)
    }
    public func collectUnusedAssets(now:Date = .now,gracePeriod:TimeInterval = 300) throws -> Int {
        try database.write { db in
            var referenced=Set<String>()
            for data in try Data.fetchAll(db,sql:"SELECT envelope FROM entities WHERE kind='clip' AND deleted=0") {
                if let payload=try CanonicalJSON.decode(SyncEnvelope.self,from:data).payload,
                   let name=try CanonicalJSON.decode(ClipRecord.self,from:payload).imageFileName {referenced.insert(name)}
            }
            let inbox=directory.appendingPathComponent("Inbox")
            if FileManager.default.fileExists(atPath:inbox.path) {
                for url in try FileManager.default.contentsOfDirectory(at:inbox,includingPropertiesForKeys:nil) where url.pathExtension == "json" {
                    if let data=try? LibraryArchive.boundedRead(url),let clip=try? CanonicalJSON.decode(ClipRecord.self,from:data),let name=clip.imageFileName {referenced.insert(name)}
                }
            }
            var removed=0
            for url in try FileManager.default.contentsOfDirectory(at:assets.directory,includingPropertiesForKeys:nil) {
                let name=url.lastPathComponent
                if referenced.contains(name) {
                    try db.execute(sql:"DELETE FROM assetGarbage WHERE name=?",arguments:[name]);continue
                }
                if let noticed=try Double.fetchOne(db,sql:"SELECT noticed FROM assetGarbage WHERE name=?",arguments:[name]) {
                    if now.timeIntervalSince1970-noticed >= gracePeriod {
                        try FileManager.default.removeItem(at:assets.url(for:name))
                        try db.execute(sql:"DELETE FROM assetGarbage WHERE name=?",arguments:[name]);removed += 1
                    }
                } else {
                    try db.execute(sql:"INSERT INTO assetGarbage VALUES (?,?)",arguments:[name,now.timeIntervalSince1970])
                }
            }
            return removed
        }
    }
}

public struct SearchService: Sendable {
    public let repository: LibraryRepository
    public init(repository: LibraryRepository) { self.repository = repository }
    public func search(_ query: LibraryQuery) async throws -> [ClipRecord] {
        try await Task.detached(priority: .userInitiated) { try repository.search(query) }.value
    }
}
