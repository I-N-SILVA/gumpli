import Foundation
import Observation
import GumpliCore

@Observable @MainActor
public final class LibraryViewModel {
    public let repository: LibraryRepository
    public let sync: SyncCoordinator
    public var query = LibraryQuery()
    public private(set) var clips: [ClipRecord] = []
    public private(set) var packs: [PackRecord] = []
    public private(set) var sources: [LibraryFacet] = []
    public private(set) var devices: [LibraryFacet] = []
    public var selected: ClipRecord?
    public var error: String?
    public var notice: String? { didSet { if notice != nil { feedbackSequence &+= 1 } } }
    public private(set) var feedbackSequence = 0
    public private(set) var successSequence = 0
    public private(set) var isSaving = false
    public private(set) var isLoading = false
    public private(set) var hasMore = false
    public var onWillMutate: (() async -> Void)?
    public var onDidMutate: (() async -> Void)?
    @ObservationIgnored private var refreshGeneration = 0

    public init(repository: LibraryRepository, sync: SyncCoordinator) {
        self.repository = repository; self.sync = sync
    }
    public func showNotice(_ message:String, success:Bool = true) {
        notice = message
        if success { successSequence &+= 1 }
    }
    public func refresh(append: Bool = false) async {
        refreshGeneration += 1; let generation = refreshGeneration
        isLoading = true
        let repository = repository
        var request = query
        request.offset = append ? clips.count : 0
        do {
            let result = try await Task.detached(priority: .userInitiated) {
                (try repository.search(request), try repository.packs(), try repository.facets())
            }.value
            guard generation == refreshGeneration, !Task.isCancelled else { return }
            clips = append ? clips + result.0 : result.0
            packs = result.1; sources = result.2.sources; devices = result.2.devices
            hasMore = result.0.count == request.limit
            if let selected { self.selected = clips.first { $0.id == selected.id } }
            error = nil; isLoading = false
        } catch {
            guard generation == refreshGeneration else { return }
            self.error = error.localizedDescription; isLoading = false
        }
    }
    @discardableResult
    public func perform(_ action: @escaping @Sendable (LibraryRepository) throws -> Void) async -> Bool {
        guard !isSaving else { return false }
        isSaving = true
        error = nil
        defer { isSaving = false }
        await onWillMutate?()
        let repository = repository
        do {
            try await Task.detached(priority:.userInitiated) { try action(repository) }.value
            await onDidMutate?()
            await refresh(); await sync.localChangesOccurred()
            return true
        } catch { self.error = error.localizedDescription;return false }
    }
    public func createPack(name: String) async {
        let position = (packs.map(\.position).max() ?? -1) + 1
        if await perform({ _ = try $0.savePack(.init(name:name,position:position)) }) { showNotice("Pack created") }
    }
    public func createText(_ text: String) async {
        let packID = query.packID
        let saved = await perform { repo in
            _ = try repo.saveClip(.init(type:.text,text:text,sourceAppName:"Gumpli",deviceID:repo.deviceID,deviceName:Self.deviceName), inPack: packID)
        }
        if saved, query != LibraryQuery(packID:packID) {
            query = .init(packID:packID)
            await refresh()
        }
        if saved { showNotice("Clip saved") }
    }
    public func save(_ clip: ClipRecord, to pack: PackRecord) async {
        if await perform({ repo in _ = try repo.saveMembership(.init(packID:pack.id,clipID:clip.id,position: -Date().timeIntervalSince1970)) }) {
            showNotice("Saved to " + pack.name)
        }
    }
    public func rename(_ clip: ClipRecord, to title: String) async {
        await perform { try $0.renameClip(clip.id,to:title) }
    }
    public func editedCopy(_ clip: ClipRecord, text: String) async {
        var copy = clip; copy.id = UUID(); copy.text = text; copy.rtfData = nil; copy.htmlData = nil
        copy.type = .text; copy.createdAt = .now; copy.customTitle = nil; copy.inHistory = true
        let savedCopy = copy
        await perform { _ = try $0.saveClip(savedCopy) }
    }
    public func importPesty(_ url: URL) async {
        await perform { repo in _ = try PestyImporter.importLibrary(at:url,into:repo) }
    }
    public func restore(_ url: URL) async {
        await perform { repo in _ = try LibraryArchive.restore(from:url,into:repo) }
    }
    public func export(to url: URL) async {
        await perform { repo in try LibraryArchive.export(from:repo,to:url) }
        if error == nil { showNotice("Library archive exported") }
    }
    public nonisolated static var deviceName: String {
        #if os(macOS)
        Host.current().localizedName ?? "Mac"
        #else
        "iPhone or iPad"
        #endif
    }
}
