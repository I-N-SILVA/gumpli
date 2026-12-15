import Foundation
import CloudKit
import Observation

@Observable @MainActor
public final class SyncCoordinator: CKSyncEngineDelegate {
    public private(set) var status = "Sync is off"
    public private(set) var isEnabled = false
    public private(set) var needsAccountChoice = false
    public private(set) var lastSuccess: Date?
    public var willApplyRemote: (() async -> Void)?
    public var didApplyRemote: (() async -> Void)?
    @ObservationIgnored private let repository: LibraryRepository
    @ObservationIgnored private let containerID: String?
    @ObservationIgnored private var engine: CKSyncEngine?
    @ObservationIgnored private let zoneID = CKRecordZone.ID(zoneName: "GumpliLibraryV1")
    @ObservationIgnored private var generation = 0

    public init(repository: LibraryRepository, containerID: String? = nil) {
        self.repository = repository
        self.containerID = containerID
    }

    public func start(allowUploadToChangedAccount: Bool = false) async {
        guard engine == nil else { return }
        let flag = Bundle.main.object(forInfoDictionaryKey: "GumpliCloudEnabled")
        let configured = (flag as? Bool == true) || ["YES", "true", "1"].contains(flag as? String ?? "")
        guard let containerID, !containerID.isEmpty, configured else {
            status = "This local build has no iCloud signing configuration. Your library works offline."
            return
        }
        generation += 1
        let token = generation
        status = "Checking iCloud…"
        do {
            let container = CKContainer(identifier: containerID)
            guard try await container.accountStatus() == .available else {
                status = "Sign in to iCloud to sync. Your library remains on this device."
                return
            }
            let account = try await container.userRecordID().recordName
            let stored = try repository.metadata("cloud-account").flatMap { String(data: $0, encoding: .utf8) }
            if let stored, stored != account, !allowUploadToChangedAccount {
                needsAccountChoice = true; throw LibraryFailure.accountChanged
            }
            guard token == generation else { return }
            if stored != account {
                try repository.resetCloudBookkeeping()
                try repository.setMetadata("cloud-account", value: Data(account.utf8))
            }
            let state = try repository.metadata("cloud-engine-state").map {
                try CanonicalJSON.decode(CKSyncEngine.State.Serialization.self, from: $0)
            }
            let configuration = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                                                           stateSerialization: state, delegate: self)
            let newEngine = CKSyncEngine(configuration)
            engine = newEngine; isEnabled = true; needsAccountChoice = false
            if state == nil {
                newEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                try repository.enqueueAll()
            }
            status = "Syncing…"
            try await enqueuePending()
            try await newEngine.fetchChanges()
            guard token == generation else { return }
            status = "iCloud sync is on"
        } catch {
            guard token == generation else { return }
            status = error.localizedDescription
            if engine == nil { isEnabled = false }
        }
    }

    public func stop() {
        generation += 1; engine = nil; isEnabled = false
        status = "Sync is off. Your library stays on this device."
    }

    public func syncNow() async {
        guard let engine else { await start(); return }
        let token = generation
        do {
            status = "Syncing…"
            await willApplyRemote?()
            try await enqueuePending()
            try await engine.sendChanges()
            try await engine.fetchChanges()
            guard token == generation else { return }
            lastSuccess = .now; status = "Up to date"
        } catch {
            guard token == generation else { return }
            status = "Sync is waiting: " + error.localizedDescription
        }
    }

    public func localChangesOccurred() async {
        guard engine != nil else { return }
        do { try await enqueuePending() }
        catch { status = "Changes are saved locally. Sync is waiting: " + error.localizedDescription }
    }
    private func enqueuePending() async throws {
        let pending = try await Task.detached { [repository] in try repository.pendingChanges() }.value
        engine?.state.add(pendingRecordZoneChanges: pending.map { .saveRecord(recordID($0.name)) })
    }
    private func recordID(_ name: String) -> CKRecord.ID { .init(recordName: name, zoneID: zoneID) }

    private func cloudRecord(_ id: CKRecord.ID) async throws -> CKRecord? {
        guard let envelope = try repository.envelope(named: id.recordName) else { return nil }
        let record: CKRecord
        if let fields = try repository.metadata("cloud-record:" + id.recordName) {
            let decoder = try NSKeyedUnarchiver(forReadingFrom: fields)
            decoder.requiresSecureCoding = true
            guard let decoded = CKRecord(coder: decoder) else { throw LibraryFailure.invalidArchive("iCloud record state is damaged.") }
            record = decoded
        } else { record = CKRecord(recordType: "GumpliEntity", recordID: id) }
        let data = try CanonicalJSON.encode(envelope)
        let staging = repository.directory.appendingPathComponent("SyncStaging", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if data.count < 200_000 {
            record["envelope"] = data; record["payloadAsset"] = nil
        } else {
            let url = staging.appendingPathComponent(StableID.digest(data) + ".json")
            try data.write(to: url, options: .atomic)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            record["payloadAsset"] = CKAsset(fileURL: url); record["envelope"] = nil
        }
        record["image"] = nil
        if !envelope.deleted, envelope.kind == .clip, let payload = envelope.payload,
           let name = try CanonicalJSON.decode(ClipRecord.self, from: payload).imageFileName {
            let url = try repository.assets.url(for: name)
            guard FileManager.default.fileExists(atPath: url.path) else { throw LibraryFailure.missingAsset(name) }
            record["image"] = CKAsset(fileURL: url)
        }
        return record
    }

    private func decode(_ record: CKRecord) throws -> SyncEnvelope {
        let data: Data
        if let inline = record["envelope"] as? Data { data = inline }
        else if let url = (record["payloadAsset"] as? CKAsset)?.fileURL { data = try LibraryArchive.boundedRead(url) }
        else { throw LibraryFailure.invalidArchive("An iCloud record has no content.") }
        let envelope = try CanonicalJSON.decode(SyncEnvelope.self, from: data)
        guard envelope.name == record.recordID.recordName else { throw LibraryFailure.invalidArchive("iCloud record identity mismatch.") }
        if envelope.kind == .clip, !envelope.deleted, let payload = envelope.payload,
           let name = try CanonicalJSON.decode(ClipRecord.self, from: payload).imageFileName,
           let url = (record["image"] as? CKAsset)?.fileURL {
            let bytes=try LibraryArchive.boundedRead(url)
            let clip=try CanonicalJSON.decode(ClipRecord.self,from:payload)
            if let expected=clip.imageHash,StableID.digest(bytes) != expected {throw LibraryFailure.invalidArchive("An iCloud image failed its integrity check.")}
            try repository.assets.write(bytes, named: name)
        }
        return envelope
    }
    private func saveFields(_ record: CKRecord) throws {
        let encoder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: encoder); encoder.finishEncoding()
        try repository.setMetadata("cloud-record:" + record.recordID.recordName, value: encoder.encodedData)
    }

    public func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        guard engine === syncEngine else { return }
        do {
            switch event {
            case .stateUpdate(let update):
                try repository.setMetadata("cloud-engine-state", value: CanonicalJSON.encode(update.stateSerialization))
            case .accountChange(let change):
                switch change.changeType {
                case .signOut, .switchAccounts:
                    stop(); needsAccountChoice = true; status = LibraryFailure.accountChanged.localizedDescription
                case .signIn: break
                @unknown default: break
                }
            case .fetchedRecordZoneChanges(let fetched):
                await willApplyRemote?()
                guard engine === syncEngine else { return }
                let envelopes = try fetched.modifications.map { try decode($0.record) }
                try await Task.detached { [repository] in try repository.merge(envelopes) }.value
                for modification in fetched.modifications { try saveFields(modification.record) }
                // Our app uses tombstone records, not hard record deletion. A
                // foreign hard deletion needs a fresh local tombstone too.
                for deletion in fetched.deletions {
                    if let local = try repository.envelope(named: deletion.recordID.recordName) {
                        var removed = local; removed.deleted = true; removed.payload = nil
                        removed.revision.counter += 1
                        try repository.merge([removed])
                    }
                }
                await didApplyRemote?()
                try await enqueuePending()
            case .sentRecordZoneChanges(let sent):
                let acknowledged = try sent.savedRecords.map { try decode($0) }
                try repository.acknowledge(acknowledged)
                for envelope in acknowledged {
                    let name=StableID.digest(try CanonicalJSON.encode(envelope))+".json"
                    let file=repository.directory.appendingPathComponent("SyncStaging").appendingPathComponent(name)
                    if FileManager.default.fileExists(atPath:file.path) {try FileManager.default.removeItem(at:file)}
                }
                for record in sent.savedRecords { try saveFields(record) }
                for failure in sent.failedRecordSaves {
                    if failure.error.code == .serverRecordChanged, let server = failure.error.serverRecord {
                        await willApplyRemote?()
                        try repository.merge([decode(server)]); try saveFields(server)
                        await didApplyRemote?()
                        syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(failure.record.recordID)])
                    } else if failure.error.code == .zoneNotFound {
                        syncEngine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                        syncEngine.state.add(pendingRecordZoneChanges: [.saveRecord(failure.record.recordID)])
                    } else {
                        status = "Some changes are saved locally and waiting to upload: " + failure.error.localizedDescription
                    }
                }
                try await enqueuePending()
                if sent.failedRecordSaves.isEmpty { lastSuccess = .now; status = "Up to date" }
            case .fetchedDatabaseChanges(let changes):
                if changes.deletions.contains(where: { $0.zoneID == zoneID }) {
                    stop(); needsAccountChoice = true
                    status = "The iCloud library was removed. Sync is paused; your local library is safe."
                }
            default: break
            }
        } catch {
            // Do not checkpoint a cursor past a batch that failed to commit.
            // A restart performs a replay-safe full fetch instead.
            stop()
            try? repository.setMetadata("cloud-engine-state", value:nil)
            status = "Sync is paused. Try Sync Now to retry: " + error.localizedDescription
        }
    }

    public func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext,
                                          syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        guard engine === syncEngine else { return nil }
        let pending = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard !pending.isEmpty else { return nil }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: pending) { [weak self] id in
            await self?.recordForBatch(id, engine: syncEngine)
        }
    }
    private func recordForBatch(_ id: CKRecord.ID, engine expected: CKSyncEngine) async -> CKRecord? {
        guard engine === expected else { return nil }
        do { return try await cloudRecord(id) }
        catch { status = "Upload paused: " + error.localizedDescription; return nil }
    }
}
