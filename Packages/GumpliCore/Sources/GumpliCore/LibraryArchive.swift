import Foundation

public struct ImportReport: Sendable {
    public var imported: Int
    public var alreadyPresent: Int
    public var warnings: [String]
    public var summary: String {
        "Imported \(imported) clips; \(alreadyPresent) already present." +
        (warnings.isEmpty ? "" : " \(warnings.count) assets could not be imported.")
    }
}

public struct LibraryArchive: Codable, Sendable {
    public var format = "Gumpli"
    public var version = 1
    public var library: LibrarySnapshot
    public var assets: [String: Data]
    public static let maximumBytes = 100 * 1_024 * 1_024

    public static func export(from repository: LibraryRepository, to url: URL) throws {
        let snapshot = try repository.snapshot()
        var assets: [String: Data] = [:]
        for name in Set(snapshot.clips.compactMap(\.imageFileName)) {
            // A missing image must be reported rather than omitted from a backup
            // that is presented as complete.
            guard let data = try? repository.assets.data(for: name) else { throw LibraryFailure.missingAsset(name) }
            assets[name] = data
        }
        let archive = LibraryArchive(library: snapshot, assets: assets)
        let data = try CanonicalJSON.encode(archive)
        guard data.count <= maximumBytes else { throw LibraryFailure.unavailable("This archive exceeds the current 100 MB portable archive limit.") }
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public static func restore(from url: URL, into repository: LibraryRepository) throws -> ImportReport {
        let data = try boundedRead(url)
        let archive = try CanonicalJSON.decode(Self.self, from: data)
        guard archive.format == "Gumpli", archive.version == 1 else {
            throw LibraryFailure.invalidArchive("This archive format or version is not supported.")
        }
        try validate(archive.library)
        for (name, _) in archive.assets { try AssetStore.validate(name) }
        for clip in archive.library.clips {
            if let name = clip.imageFileName, archive.assets[name] == nil {
                throw LibraryFailure.invalidArchive("An image required by a clip is missing.")
            }
            if let name=clip.imageFileName,let expected=clip.imageHash,let data=archive.assets[name],
               StableID.digest(data) != expected {
                throw LibraryFailure.invalidArchive("An image failed its integrity check.")
            }
        }
        // Content-address imported assets to avoid overwriting existing images
        // from another library which happened to use the same filename.
        var snapshot = archive.library
        var names: [String: String] = [:]
        for (name, bytes) in archive.assets { names[name] = try repository.assets.put(bytes) }
        for index in snapshot.clips.indices {
            if let name = snapshot.clips[index].imageFileName {
                snapshot.clips[index].imageFileName = names[name]
                snapshot.clips[index].imageHash = archive.assets[name].map(StableID.digest)
            }
        }
        let imported = try repository.importSnapshot(snapshot,restoreRetentionIfEmpty:true)
        return ImportReport(imported: imported, alreadyPresent: snapshot.clips.count - imported, warnings: [])
    }

    static func boundedRead(_ url: URL) throws -> Data {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isSymbolicLinkKey, .isRegularFileKey])
        guard values.isSymbolicLink != true, values.isRegularFile == true,
              let size = values.fileSize, size <= maximumBytes else {
            throw LibraryFailure.invalidArchive("Choose a regular file smaller than 100 MB.")
        }
        return try Data(contentsOf: url)
    }
    static func validate(_ snapshot: LibrarySnapshot) throws {
        guard Set(snapshot.clips.map(\.id)).count == snapshot.clips.count,
              Set(snapshot.packs.map(\.id)).count == snapshot.packs.count,
              Set(snapshot.memberships.map(\.id)).count == snapshot.memberships.count,
              snapshot.packs.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.position.isFinite }),
              snapshot.memberships.allSatisfy({ $0.position.isFinite }),
              snapshot.clips.allSatisfy({ $0.createdAt.timeIntervalSince1970.isFinite }) else {
            throw LibraryFailure.invalidArchive("Duplicate identities or invalid metadata were found.")
        }
        let clipIDs = Set(snapshot.clips.map(\.id)), packIDs = Set(snapshot.packs.map(\.id))
        guard snapshot.memberships.allSatisfy({ clipIDs.contains($0.clipID) && packIDs.contains($0.packID) }) else {
            throw LibraryFailure.invalidArchive("A Pack refers to an item that is not in the archive.")
        }
        for name in snapshot.clips.compactMap(\.imageFileName) { try AssetStore.validate(name) }
    }
}

/// Decoder for Pesty 1.x's original Swift Codable representation. Dates use
/// Swift's reference epoch, matching the source app, not Unix timestamps.
public enum PestyImporter {
    private struct LegacyClip: Codable {
        var id: UUID; var type: ContentType; var text: String?; var rtfData: Data?; var htmlData: Data?
        var imageFileName: String?; var imageHash: String?; var fileURLs: [String]; var colorHex: String?
        var sourceBundleID: String?; var sourceAppName: String?; var customTitle: String?; var createdAt: Date
        var record: ClipRecord {
            ClipRecord(id: id, type: type, text: text, rtfData: rtfData, htmlData: htmlData,
                       imageFileName: imageFileName, imageHash: imageHash, fileURLs: fileURLs,
                       colorHex: colorHex, sourceBundleID: sourceBundleID, sourceAppName: sourceAppName,
                       customTitle: customTitle, createdAt: createdAt, deviceName: "Imported from Pesty")
        }
    }
    private struct Board: Codable { var id: UUID; var name: String; var colorHex: String; var items: [LegacyClip] }
    private struct Snapshot: Codable { var history: [LegacyClip]; var pinboards: [Board] }

    public static func importLibrary(at directory: URL, into repository: LibraryRepository) throws -> ImportReport {
        let decoded = try CanonicalJSON.decode(Snapshot.self, from: LibraryArchive.boundedRead(directory.appendingPathComponent("store.json")))
        var clips: [UUID: ClipRecord] = [:], memberships: [PackMembership] = [], packs: [PackRecord] = []
        var warnings: [String] = []
        var imageNames: [String: (String, String)] = [:]
        func prepare(_ value: LegacyClip, inHistory: Bool) throws -> ClipRecord {
            var clip = value.record; clip.inHistory = inHistory
            if let name = clip.imageFileName {
                try AssetStore.validate(name)
                if imageNames[name] == nil {
                    let source = directory.appendingPathComponent("images", isDirectory: true).appendingPathComponent(name)
                    if let data = try? LibraryArchive.boundedRead(source) {
                        imageNames[name] = (try repository.assets.put(data), StableID.digest(data))
                    } else { warnings.append("An image in the source library is unavailable.") }
                }
                if let mapping = imageNames[name] { clip.imageFileName = mapping.0; clip.imageHash = mapping.1 }
                else { clip.imageFileName = "missing-" + clip.id.uuidString + ".png" }
            }
            return clip
        }
        for value in decoded.history {
            let clip = try prepare(value, inHistory: true)
            guard clips[clip.id] == nil else { throw LibraryFailure.invalidArchive("Duplicate IDs in history.") }
            clips[clip.id] = clip
        }
        for (index, board) in decoded.pinboards.enumerated() {
            packs.append(PackRecord(id: board.id, name: board.name, colorHex: board.colorHex, position: Double(index)))
            for (position, value) in board.items.enumerated() {
                var clip = try prepare(value, inHistory: false)
                if let existing = clips[clip.id], existing.contentHash != clip.contentHash {
                    // Old pinboards could contain an independent edit with the same
                    // UUID. Preserve it under a deterministic, repeatable identity.
                    clip.id = StableID.uuid("pesty:\(board.id):\(clip.id)")
                }
                if clips[clip.id] == nil { clips[clip.id] = clip }
                memberships.append(PackMembership(packID: board.id, clipID: clip.id, position: Double(position)))
            }
        }
        let snapshot = LibrarySnapshot(clips: Array(clips.values), packs: packs, memberships: memberships)
        try LibraryArchive.validate(snapshot)
        let imported = try repository.importSnapshot(snapshot)
        return ImportReport(imported: imported, alreadyPresent: snapshot.clips.count - imported, warnings: warnings)
    }
}
