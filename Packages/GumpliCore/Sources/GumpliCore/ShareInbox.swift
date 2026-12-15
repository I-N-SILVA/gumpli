import Foundation

/// Each share is an independent, atomically published file. The extension never
/// reads or rewrites the main library, so simultaneous shares cannot lose clips.
public enum ShareInbox {
    public static func publish(_ clip: ClipRecord, image: Data? = nil, at root: URL) throws {
        let directory = root.appendingPathComponent("Inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        var clip = clip
        if let image { clip.imageFileName = try AssetStore(directory: root.appendingPathComponent("images")).put(image) }
        if let name = clip.imageFileName { try AssetStore.validate(name) }
        let url = directory.appendingPathComponent(clip.id.uuidString + ".json")
        try CanonicalJSON.encode(clip).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    public static func drain(at root: URL, into repository: LibraryRepository) throws -> Int {
        let directory = root.appendingPathComponent("Inbox", isDirectory: true)
        guard FileManager.default.fileExists(atPath: directory.path) else { return 0 }
        var imported = 0
        var malformed = 0
        for url in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            where url.pathExtension == "json" {
            do {
                var clip = try CanonicalJSON.decode(ClipRecord.self, from: LibraryArchive.boundedRead(url))
                if clip.deviceID.isEmpty { clip.deviceID = repository.deviceID }
                if let name = clip.imageFileName, root.appendingPathComponent("images") != repository.assets.directory {
                    let source = try AssetStore(directory: root.appendingPathComponent("images")).data(for: name)
                    try repository.assets.write(source, named: name)
                }
                imported += try repository.importSnapshot(.init(clips: [clip]))
                try FileManager.default.removeItem(at: url)
            } catch is DecodingError {
                malformed += 1
                // Quarantine the individual entry and keep importing valid shares.
                try FileManager.default.moveItem(at: url, to: url.deletingPathExtension().appendingPathExtension("invalid"))
            }
        }
        if malformed > 0 { throw LibraryFailure.unavailable("\(malformed) damaged shared items were set aside; valid items were saved.") }
        return imported
    }
}
