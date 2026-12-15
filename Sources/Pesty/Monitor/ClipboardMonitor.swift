import AppKit
import CryptoKit
import Observation
import GumpliCore

struct ClipboardSource {
    var bundleID:String?
    var name:String?
    var previousBundleID:String?
}

@Observable @MainActor
final class ClipboardMonitor {
    private static let sourceType = NSPasteboard.PasteboardType("org.nspasteboard.source")
    private static let htmlCaptureLimit = 64 * 1024
    private let pasteboard:NSPasteboard
    private let injectedStore:ClipboardStore?
    private let sourceProvider:(()->ClipboardSource)?
    private var store:ClipboardStore {injectedStore ?? .shared}
    private var lastChangeCount: Int
    private var timer: Timer?

    var suppressUntilChangeCount: Int = -1
    private(set) var isPaused = false
    private(set) var ignoresNextCopy = false
    private(set) var isRunning = false
    private(set) var accessDenied = false
    private(set) var lastCapturedAt: Date?

    private struct ReadSnapshot {var item:ClipItem;var imageData:Data?}

    init(pasteboard:NSPasteboard = .general,store:ClipboardStore? = nil,sourceProvider:(()->ClipboardSource)? = nil) {
        self.pasteboard=pasteboard;self.injectedStore=store;self.sourceProvider=sourceProvider
        lastChangeCount = pasteboard.changeCount
    }

    func start() {
        timer?.invalidate()
        // Starting capture does not import copies made while it was inactive.
        lastChangeCount = pasteboard.changeCount
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        isRunning = true
    }

    func stop() { timer?.invalidate(); timer = nil; isRunning = false }

    func togglePause() { isPaused.toggle() }
    func ignoreNextCopy() {ignoresNextCopy=true}

    func poll() {
        if #available(macOS 15.4, *) {
            let denied = pasteboard.accessBehavior == .alwaysDeny
            if accessDenied != denied {accessDenied = denied}
        }
        let current = pasteboard.changeCount
        guard current != lastChangeCount else { return }
        guard !isPaused, store.repository != nil else {lastChangeCount=current;return}
        if accessDenied { return }
        if current == suppressUntilChangeCount {lastChangeCount=current;return}
        if ignoresNextCopy {lastChangeCount=current;ignoresNextCopy=false;return}
        let snapshot=makeItem()
        // A second copy may occur while an image/RTF payload is read. Reject
        // that mixed snapshot and retry the new generation next tick. Image
        // bytes are kept in memory until this check, never written prematurely.
        guard pasteboard.changeCount == current else{return}
        lastChangeCount=current
        guard var snapshot else{return}
        if let image=snapshot.imageData {
            guard let name=store.storeImageData(image) else{return}
            snapshot.item.imageFileName=name
        }
        store.addCaptured(snapshot.item)
        lastCapturedAt = Date()
    }

    private func makeItem() -> ReadSnapshot? {
        let types = pasteboard.types ?? []
        guard CapturePolicy.allows(types:Set(types.map(\.rawValue)),sourceIDs:[],excludedApps:[],
            ignoredTypes:Set(Settings.shared.ignoredPasteboardTypes),ignoreGenerated:Settings.shared.ignoreConcealed) else{return nil}

        let declaredSourceID = Self.validatedSourceBundleID(pasteboard.string(forType: Self.sourceType))
        let origin=sourceProvider?() ?? currentSource()
        let bundleID: String?
        let appName: String?
        if let declaredSourceID {
            bundleID = declaredSourceID
            appName = applicationName(forBundleID: declaredSourceID)
        } else {
            bundleID = origin.bundleID
            appName = origin.name
        }

        // The pasteboard is polled every 0.2s, so by the time a copy is noticed the user
        // may already have switched away from the app they copied from. Check the app
        // that was frontmost a moment ago as well: a false positive costs one skipped
        // clip, a false negative leaks a password into history and into iCloud.
        guard CapturePolicy.allows(types:Set(types.map(\.rawValue)),
            sourceIDs:[declaredSourceID,origin.bundleID,origin.previousBundleID],
            excludedApps:Set(Settings.shared.ignoredSourceAppBundleIDs),
            ignoredTypes:Set(Settings.shared.ignoredPasteboardTypes),ignoreGenerated:Settings.shared.ignoreConcealed) else{return nil}

        func decorate(_ item: inout ClipItem) {
            item.sourceBundleID = bundleID
            item.sourceAppName = appName
        }

        if let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                             options: [.urlReadingFileURLsOnly: true]) as? [URL],
           !urls.isEmpty {
            var item = ClipItem(type: .file,
                                text: urls.map(\.lastPathComponent).joined(separator: ", "),
                                fileURLs: urls.map(\.absoluteString))
            decorate(&item)
            return ReadSnapshot(item:item)
        }

        if types.contains(.png) || types.contains(.tiff) {
            if let data = pngData() {
                let hash = Self.sha256Hex(data)
                var item = ClipItem(type: .image,text:pasteboard.string(forType:.string),
                                    rtfData:pasteboard.data(forType:.rtf),imageHash:hash)
                decorate(&item)
                return ReadSnapshot(item:item,imageData:data)
            }
        }

        let rtf = pasteboard.data(forType: .rtf)
        // Browsers often provide HTML with no RTF; keep it for the Markdown
        // and Clean Formatting paste conversions without changing how the
        // clip is classified. RTF already serves those conversions, so HTML
        // is stored only when there is none, and only up to a bound that
        // keeps store.json, rewritten on every capture, from growing by the
        // size of every web page copied from.
        var html = rtf == nil ? pasteboard.data(forType: .html) : nil
        if let data = html, data.count > Self.htmlCaptureLimit { html = nil }
        if let string = pasteboard.string(forType: .string), !string.isEmpty {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            let type: ClipType
            if rtf != nil {
                type = .richText
            } else if isLink(trimmed) {
                type = .link
            } else {
                type = .text
            }
            var item = ClipItem(type: type, text: string, rtfData: rtf, htmlData: html)
            decorate(&item)
            return ReadSnapshot(item:item)
        }

        if hasColorType(types), let color = NSColor(from: pasteboard) {
            var item = ClipItem(type: .color, colorHex: color.usingColorSpace(.sRGB)?.hexString)
            decorate(&item)
            return ReadSnapshot(item:item)
        }

        return nil
    }

    private func currentSource()->ClipboardSource {
        let front=NSWorkspace.shared.frontmostApplication
        let source=(front == nil || front?.bundleIdentifier == Bundle.main.bundleIdentifier)
            ? AppController.shared.lastActiveApp : front
        return ClipboardSource(bundleID:source?.bundleIdentifier,name:source?.localizedName,
                               previousBundleID:AppController.shared.lastActiveApp?.bundleIdentifier)
    }

    private func hasColorType(_ types: [NSPasteboard.PasteboardType]) -> Bool {
        types.contains { $0.rawValue.localizedCaseInsensitiveContains("color") }
    }

    private static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func pngData() -> Data? {
        if let data = pasteboard.data(forType: .png) { return data }
        guard let tiff = pasteboard.data(forType: .tiff),
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    private static func validatedSourceBundleID(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty, raw.count <= 255, raw.contains(".") else { return nil }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-")
        guard raw.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return raw
    }

    private func applicationName(forBundleID bundleID: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
              let bundle = Bundle(url: url) else { return nil }
        return (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
    }

    private func isLink(_ s: String) -> Bool {
        guard !s.contains(" "), !s.contains("\n"),
              let url = URL(string: s),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil else { return false }
        return true
    }
}

private extension NSColor {
    convenience init?(from pasteboard: NSPasteboard) {
        guard let objs = pasteboard.readObjects(forClasses: [NSColor.self], options: nil) as? [NSColor],
              let c = objs.first else { return nil }
        self.init(cgColor: c.cgColor)
    }
}
