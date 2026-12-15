import Foundation
import CoreGraphics
import ImageIO

/// Decode a display-sized frame directly from disk without retaining original
/// image bytes or building a full-resolution platform image on the main thread.
public enum ImagePreviewDecoder {
    public static func decode(at url: URL, maxPixelSize: Int) throws -> CGImage {
        guard (32...2048).contains(maxPixelSize),
              let source = CGImageSourceCreateWithURL(url as CFURL,
                [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
              ] as CFDictionary) else {
            throw LibraryFailure.unavailable("This image preview could not be loaded. The original is unchanged.")
        }
        return image
    }
}

/// Serializes image decoding and limits cached decoded pixels to 24 MiB.
/// Views own their displayed frame separately; this is a cache budget, not a
/// promise about the process's total memory use.
public actor ImagePreviewCache {
    public static let shared = ImagePreviewCache()
    public let byteLimit: Int
    private struct Entry {
        var image: CGImage
        var cost: Int
        var lastUsed: UInt64
    }
    private var entries: [String: Entry] = [:]
    private var clock: UInt64 = 0
    public private(set) var cachedByteCount = 0

    public init(byteLimit: Int = 24 * 1024 * 1024) { self.byteLimit = max(0, byteLimit) }

    public func image(named name: String, assets: AssetStore, maxPixelSize: Int) throws -> CGImage {
        try Task.checkCancellation()
        let url = try assets.url(for: name)
        let values = try url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let key = url.path + "|\(values.contentModificationDate?.timeIntervalSince1970 ?? 0)|\(values.fileSize ?? 0)|\(maxPixelSize)"
        clock += 1
        if var entry = entries[key] {
            entry.lastUsed = clock; entries[key] = entry
            return entry.image
        }
        let image = try ImagePreviewDecoder.decode(at: url, maxPixelSize: maxPixelSize)
        try Task.checkCancellation()
        let cost = image.bytesPerRow * image.height
        if cost <= byteLimit {
            while cachedByteCount + cost > byteLimit, let oldest = entries.min(by: { $0.value.lastUsed < $1.value.lastUsed }) {
                cachedByteCount -= oldest.value.cost
                entries.removeValue(forKey: oldest.key)
            }
            entries[key] = Entry(image: image, cost: cost, lastUsed: clock)
            cachedByteCount += cost
        }
        return image
    }
}
