import Foundation

public final class AssetStore: @unchecked Sendable {
    public let directory: URL
    public init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
    }
    public static func validate(_ name: String) throws {
        guard !name.isEmpty, name != ".", name != "..", name.utf8.count < 240,
              !name.contains("/"), !name.contains("\\"), !name.contains("\0"), !name.hasPrefix(".") else {
            throw LibraryFailure.invalidArchive("An asset has an invalid filename.")
        }
    }
    public func url(for name: String) throws -> URL {
        try Self.validate(name)
        let url = directory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: url.path),
           try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == true {
            throw LibraryFailure.invalidArchive("Symbolic links are not accepted as assets.")
        }
        return url
    }
    public func put(_ data: Data, extension suffix: String = "png") throws -> String {
        let name = StableID.digest(data) + "." + suffix
        try write(data, named: name)
        return name
    }
    public func write(_ data: Data, named name: String) throws {
        let target = try url(for: name)
        if let existing = try? Data(contentsOf: target), existing == data { return }
        try data.write(to: target, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: target.path)
        #endif
    }
    public func data(for name: String) throws -> Data { try Data(contentsOf: url(for: name)) }
}
