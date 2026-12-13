import Foundation
import GumpliCore

final class MacLibraryWriter: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.gumpli.library-writes", qos: .userInitiated)
    private let repository: LibraryRepository
    private var persisted: LibrarySnapshot
    private var failure: Error?
    init(repository: LibraryRepository, initial: LibrarySnapshot) {
        self.repository = repository; persisted = initial
    }
    func enqueue(_ snapshot: LibrarySnapshot, completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async { [self] in
            do {
                try repository.applyLocalSnapshot(snapshot, previous: persisted)
                persisted = snapshot; failure = nil; completion(.success(()))
            } catch { failure = error; completion(.failure(error)) }
        }
    }
    func flush() throws { try queue.sync { if let failure { throw failure } } }
    func readSnapshot() throws -> LibrarySnapshot {
        try queue.sync {
            if let failure { throw failure }
            return try repository.snapshot()
        }
    }
    func acceptLoaded(_ snapshot:LibrarySnapshot) { queue.sync { persisted=snapshot } }
}

extension ClipItem {
    init(record: ClipRecord) {
        self.init(id: record.id, type: ClipType(rawValue: record.type.rawValue) ?? .text,
                  text: record.text, rtfData: record.rtfData, htmlData: record.htmlData,
                  imageFileName: record.imageFileName, imageHash: record.imageHash,
                  fileURLs: record.fileURLs, colorHex: record.colorHex,
                  sourceBundleID: record.sourceBundleID, sourceAppName: record.sourceAppName,
                  customTitle: record.customTitle, createdAt: record.createdAt)
        deviceID = record.deviceID; deviceName = record.deviceName
    }
    func record(deviceID fallbackID: String, inHistory: Bool) -> ClipRecord {
        ClipRecord(id: id, type: ContentType(rawValue: type.rawValue) ?? .text,
                   text: text, rtfData: rtfData, htmlData: htmlData,
                   imageFileName: imageFileName, imageHash: imageHash,
                   fileURLs: fileURLs, colorHex: colorHex, sourceBundleID: sourceBundleID,
                   sourceAppName: sourceAppName, customTitle: customTitle, createdAt: createdAt,
                   deviceID: deviceID ?? fallbackID, deviceName: deviceName ?? Host.current().localizedName ?? "Mac",
                   inHistory: inHistory)
    }
}

@MainActor final class MacSync {
    static let shared = MacSync()
    let coordinator: SyncCoordinator?
    private var observer: NSObjectProtocol?
    private init() {
        if let repository = ClipboardStore.shared.repository {
            let sync = SyncCoordinator(repository: repository,
                containerID: Bundle.main.object(forInfoDictionaryKey: "GumpliCloudContainer") as? String)
            sync.willApplyRemote = { ClipboardStore.shared.saveNow() }
            sync.didApplyRemote = { await ClipboardStore.shared.reloadFromRepository() }
            coordinator = sync
            observer = NotificationCenter.default.addObserver(forName: .gumpliStoreDidSave, object: nil, queue: .main) { _ in
                Task { @MainActor in await MacSync.shared.coordinator?.localChangesOccurred() }
            }
        } else { coordinator = nil }
    }
}
