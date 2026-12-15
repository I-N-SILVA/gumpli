import Foundation
import CryptoKit

public enum ContentType: String, Codable, CaseIterable, Hashable, Sendable {
    case text, richText, link, image, file, color
}

public struct LibraryFacet: Identifiable, Hashable, Sendable {
    public var id: String
    public var label: String
    public init(id: String, label: String) { self.id = id; self.label = label }
}

public struct ClipRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var type: ContentType
    public var text: String?
    public var rtfData: Data?
    public var htmlData: Data?
    public var imageFileName: String?
    public var imageHash: String?
    public var fileURLs: [String]
    public var colorHex: String?
    public var sourceBundleID: String?
    public var sourceAppName: String?
    public var customTitle: String?
    public var createdAt: Date
    public var deviceID: String
    public var deviceName: String
    public var inHistory: Bool

    public init(id: UUID = UUID(), type: ContentType, text: String? = nil,
                rtfData: Data? = nil, htmlData: Data? = nil, imageFileName: String? = nil,
                imageHash: String? = nil, fileURLs: [String] = [], colorHex: String? = nil,
                sourceBundleID: String? = nil, sourceAppName: String? = nil,
                customTitle: String? = nil, createdAt: Date = .now,
                deviceID: String = "", deviceName: String = "", inHistory: Bool = true) {
        self.id = id; self.type = type; self.text = text; self.rtfData = rtfData
        self.htmlData = htmlData; self.imageFileName = imageFileName; self.imageHash = imageHash
        self.fileURLs = fileURLs; self.colorHex = colorHex; self.sourceBundleID = sourceBundleID
        self.sourceAppName = sourceAppName; self.customTitle = customTitle; self.createdAt = createdAt
        self.deviceID = deviceID; self.deviceName = deviceName; self.inHistory = inHistory
    }

    public var title: String {
        if let title = customTitle, !title.isEmpty { return title }
        switch type {
        case .image: return "Image"
        case .file: return fileURLs.first.flatMap(URL.init(string:))?.lastPathComponent ?? "File reference"
        case .color: return colorHex ?? "Color"
        case .link: return text.flatMap(URL.init(string:))?.host ?? text ?? "Link"
        default: return String((text ?? "Untitled clip").split(whereSeparator: \.isNewline).first?.prefix(80) ?? "")
        }
    }

    public var searchableText: String {
        [customTitle, text, sourceAppName, sourceBundleID, colorHex, deviceName,
         fileURLs.joined(separator: " ")].compactMap { $0 }.joined(separator: " ")
    }

    /// Includes representations: a plain-text match must not discard richer content.
    public var contentHash: String {
        var value = self
        value.id = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
        value.createdAt = .distantPast; value.deviceID = ""; value.deviceName = ""
        value.sourceBundleID = nil; value.sourceAppName = nil; value.inHistory = true
        value.imageFileName = imageHash == nil ? imageFileName : nil
        return StableID.digest((try? CanonicalJSON.encode(value)) ?? Data())
    }
}

public struct PackRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var colorHex: String
    public var position: Double
    public init(id: UUID = UUID(), name: String, colorHex: String = "#F562A6", position: Double = 0) {
        self.id = id; self.name = name; self.colorHex = colorHex; self.position = position
    }
}

public struct PackMembership: Codable, Equatable, Sendable {
    public var packID: UUID
    public var clipID: UUID
    public var position: Double
    public init(packID: UUID, clipID: UUID, position: Double = 0) {
        self.packID = packID; self.clipID = clipID; self.position = position
    }
    public var id: String { packID.uuidString + "_" + clipID.uuidString }
}

public struct RetentionPolicy: Codable, Equatable, Sendable {
    public var days: Int
    public var count: Int?
    public init(days: Int = 30, count: Int? = nil) { self.days = max(0, days); self.count = count.map { max(1, $0) } }
}

public struct Revision: Codable, Equatable, Comparable, Sendable {
    public var counter: Int64
    public var author: String
    public init(counter: Int64, author: String) { self.counter = counter; self.author = author }
    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.counter == rhs.counter ? lhs.author < rhs.author : lhs.counter < rhs.counter
    }
}

public enum EntityKind: String, Codable, Sendable { case clip, pack, membership, retention }

public struct SyncEnvelope: Codable, Equatable, Sendable {
    public var name: String
    public var kind: EntityKind
    public var revision: Revision
    public var parent: Revision?
    public var modifiedAt: Date
    public var deleted: Bool
    public var payload: Data?
    public init(name: String, kind: EntityKind, revision: Revision, parent: Revision? = nil,
                modifiedAt: Date = .now, deleted: Bool = false, payload: Data? = nil) {
        self.name = name; self.kind = kind; self.revision = revision; self.parent = parent
        self.modifiedAt = modifiedAt; self.deleted = deleted; self.payload = payload
    }
}

public struct LibraryQuery: Equatable, Sendable {
    public var text: String
    public var packID: UUID?
    public var type: ContentType?
    public var sourceBundleID: String?
    public var deviceID: String?
    public var since: Date?
    public var until: Date?
    public var limit: Int
    public var offset: Int
    public init(text: String = "", packID: UUID? = nil, type: ContentType? = nil,
                sourceBundleID: String? = nil, deviceID: String? = nil, since: Date? = nil,
                until: Date? = nil, limit: Int = 100, offset: Int = 0) {
        self.text = text; self.packID = packID; self.type = type; self.sourceBundleID = sourceBundleID
        self.deviceID = deviceID; self.since = since; self.until = until
        self.limit = min(500, max(1, limit)); self.offset = max(0, offset)
    }
}

public enum LibraryFailure: LocalizedError {
    case invalidArchive(String), missingAsset(String), deletedItem, unavailable(String), accountChanged
    public var errorDescription: String? {
        switch self {
        case .invalidArchive(let reason): return "The library could not be imported. \(reason)"
        case .missingAsset(let name): return "An image is unavailable: \(name)"
        case .deletedItem: return "This item was deleted. Restore it as a new clip to keep it."
        case .unavailable(let reason): return reason
        case .accountChanged: return "Your iCloud account changed. Sync is paused; choose which library to use before continuing."
        }
    }
}

public enum CanonicalJSON {
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }
    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }
}

public enum StableID {
    public static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    public static func uuid(_ value: String) -> UUID {
        let bytes = Array(SHA256.hash(data: Data(value.utf8)).prefix(16))
        return UUID(uuid: (bytes[0],bytes[1],bytes[2],bytes[3],bytes[4],bytes[5],bytes[6],bytes[7],
                           bytes[8],bytes[9],bytes[10],bytes[11],bytes[12],bytes[13],bytes[14],bytes[15]))
    }
}
