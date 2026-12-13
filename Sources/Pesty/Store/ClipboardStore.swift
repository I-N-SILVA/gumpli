import AppKit
import Observation
import GumpliCore

extension Notification.Name {
    static let gumpliStoreDidSave = Notification.Name("GumpliStoreDidSave")
}

enum BarSource: Equatable {
    case history
    case pinboard(UUID)
}

/// Whether keyboard focus currently belongs to the native search field or
/// to the clip strip. Lets the key monitor and the search field agree on
/// who owns a given keystroke without probing AppKit's first-responder
/// chain from every call site.
enum BarInputMode: Equatable {
    case cards
    case search
}

@Observable
@MainActor
final class ClipboardStore {
    static let shared = ClipboardStore(baseDirectory: CommandLine.arguments.contains("--demo")
        ? FileManager.default.temporaryDirectory.appendingPathComponent("Gumpli-Demo-" + UUID().uuidString)
        : nil)

    private(set) var history: [ClipItem] = []
    private(set) var pinboards: [Pinboard] = []

    private var undoStack = ClipUndoStack()
    /// True while a deletion can still be undone; drives the bar's Undo button.
    private(set) var hasUndoableDeletion = false
    private var undoExpirationWorkItem: DispatchWorkItem?

    var source: BarSource = .history {
        didSet { if source != oldValue { clearMultiSelection() } }
    }
    var barInputMode: BarInputMode = .cards
    var searchText: String = "" {
        didSet { if searchText != oldValue { clearMultiSelection() } }
    }
    /// The content-type narrowing applied on top of the current source, or nil
    /// for every type. Like the search query it lives for one presentation of
    /// the bar: opening the strip always starts unfiltered.
    var typeFilter: ClipType? {
        didSet {
            guard typeFilter != oldValue else { return }
            clearMultiSelection()
            selectFirst()
        }
    }
    var selectedID: UUID? {
        willSet { selectionIsPointerDriven = false }
    }
    /// Mouse selection must leave the card under the pointer for a second
    /// click. Keyboard and programmatic selection still reposition the strip.
    private(set) var selectionIsPointerDriven = false
    private(set) var multiSelectedIDs: Set<UUID> = []
    private var selectionAnchorID: UUID?

    /// Bumped every time the bar is about to present. The hosting view is
    /// built once and cached, so the strip keeps its scroll offset across
    /// hide/show; selection alone cannot reset it because the newest clip is
    /// usually already selected and `onChange` never fires for equal values.
    private(set) var barPresentationToken = 0

    var historyLimit: Int {
        get { Settings.shared.historyLimit }
        set { Settings.shared.historyLimit = newValue; trimHistory() }
    }

    private var imagesDir: URL
    private var baseDir: URL
    @ObservationIgnored private var writer: MacLibraryWriter?
    @ObservationIgnored private var writeGeneration = 0
    private(set) var repository: LibraryRepository?
    private(set) var persistenceError: String?
    private(set) var pendingWrites = 0
    private(set) var libraryVersion = 0

    static var localBase: URL {
        if let path = ProcessInfo.processInfo.environment["GUMPLI_DATA_DIR"] { return URL(fileURLWithPath: path) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Gumpli", isDirectory: true)
    }
    static var isSandboxed: Bool { ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil }
    var iCloudAvailable: Bool { Bundle.main.object(forInfoDictionaryKey: "GumpliCloudEnabled") as? Bool == true }
    var dataDirectory: URL { baseDir }

    init(baseDirectory: URL? = nil) {
        let base = baseDirectory ?? Self.localBase
        baseDir = base
        imagesDir = base.appendingPathComponent("images", isDirectory: true)
        do {
            let repository = try LibraryRepository(directory: baseDir)
            self.repository = repository
            let snapshot = try repository.snapshot()
            writer = MacLibraryWriter(repository: repository, initial: snapshot)
            applyLoaded(snapshot)
        } catch {
            // Keep the original database in place. Capture cannot silently replace
            // a damaged library with a blank, apparently healthy one.
            persistenceError = "The library could not be opened. " + error.localizedDescription
        }
    }

    private func applyLoaded(_ snapshot: LibrarySnapshot) {
        writer?.acceptLoaded(snapshot)
        let clips = Dictionary(uniqueKeysWithValues: snapshot.clips.map { ($0.id, ClipItem(record: $0)) })
        history = snapshot.clips.filter(\.inHistory).sorted { $0.createdAt > $1.createdAt }.compactMap { clips[$0.id] }
        pinboards = snapshot.packs.sorted { $0.position < $1.position }.map { pack in
            Pinboard(id: pack.id, name: pack.name, colorHex: pack.colorHex,
                     items: snapshot.memberships.filter { $0.packID == pack.id }.sorted { $0.position < $1.position }.compactMap { clips[$0.clipID] })
        }
        Settings.shared.historyRetentionMode = snapshot.retention.count == nil ? .timeInterval : .itemCount
        Settings.shared.historyRetentionDays = snapshot.retention.days
        if let count = snapshot.retention.count { Settings.shared.historyLimit = count }
        libraryVersion += 1
        selectFirst()
    }

    func reloadFromRepository() async {
        guard let writer else { return }
        let generation = writeGeneration
        do {
            let snapshot = try await Task.detached { try writer.readSnapshot() }.value
            guard generation == writeGeneration else { await reloadFromRepository(); return }
            applyLoaded(snapshot)
        } catch { persistenceError = error.localizedDescription }
    }

    /// The clips of the collection currently on screen, before any narrowing.
    var sourceItems: [ClipItem] {
        switch source {
        case .history:
            return history
        case .pinboard(let id):
            return pinboards.first(where: { $0.id == id })?.items ?? []
        }
    }

    /// How many clips of each content type the current collection holds. The
    /// filter chips use this to stay off types that have nothing to show.
    var typeCounts: [ClipType: Int] { ClipFilter.typeCounts(in: sourceItems) }

    /// Types present in the current collection, in canonical order.
    var availableTypes: [ClipType] { ClipFilter.availableTypes(in: sourceItems) }

    var visibleItems: [ClipItem] {
        ClipFilter.applying(type: typeFilter, searchText: searchText, to: sourceItems)
    }

    var selectedItem: ClipItem? {
        guard let id = selectedID else { return nil }
        return visibleItems.first(where: { $0.id == id })
    }

    /// Whether a captured clip should take the selection.
    ///
    /// The newest clip takes it only while the strip shows unfiltered history:
    /// under an active filter or query the new clip may not be visible, and
    /// selecting an invisible card would strand Return and the arrow keys on a
    /// clip the user cannot see.
    ///
    /// The exception is a narrowed list that has no valid selection left. A
    /// capture that matches the narrowing has just repopulated the strip, and
    /// leaving nothing selected would make Return and Command-C silent no-ops
    /// on cards the user can see.
    private func selectsCaptured(_ item: ClipItem) -> Bool {
        guard source == .history, multiSelectedIDs.isEmpty else { return false }
        if searchText.isEmpty && typeFilter == nil { return true }
        let hasVisibleSelection = selectedID.map { id in
            visibleItems.contains { $0.id == id }
        } ?? false
        return !hasVisibleSelection && visibleItems.contains { $0.id == item.id }
    }

    func addCaptured(_ item: ClipItem) {
        if let idx = history.firstIndex(where: { $0.sameContent(as: item) }) {
            if item.imageFileName != history[idx].imageFileName { deleteImageFile(item) }
            var existing = history.remove(at: idx)
            existing.createdAt = item.createdAt
            history.insert(existing, at: 0)
            if selectsCaptured(existing) {
                selectedID = existing.id
                selectionAnchorID = existing.id
            }
            scheduleSave()
            return
        }
        history.insert(item, at: 0)
        trimHistory()
        if selectsCaptured(item) {
            selectedID = item.id
            selectionAnchorID = item.id
        }
        scheduleSave()
    }

    /// A Copy from the Paste Bar is an intentional use of an existing clip.
    /// Promote it explicitly because the clipboard monitor correctly ignores
    /// Gumpli's own pasteboard writes, so a plain re-copy would otherwise leave
    /// the clip sitting wherever it already was in history.
    func promoteCopiedItem(_ item: ClipItem, at date: Date = .now) {
        if history.contains(where: { $0.sameContent(as: item) }) {
            var copied = item
            copied.createdAt = date
            addCaptured(copied)
            return
        }
        // A Pinboard card with no history twin: history gets its own copy, as
        // it would from any other app's copy, never the pinboard's UUID.
        var copied = item
        copied.createdAt = date
        addCaptured(copied)
    }

    /// Promotes a multi-clip paste or copy as a block: the clips end up at the
    /// front of history in the order they were given.
    func promoteCopiedItems(_ items: [ClipItem], at date: Date = .now) {
        for (offset, item) in items.reversed().enumerated() {
            promoteCopiedItem(item, at: date.addingTimeInterval(Double(offset) * 0.001))
        }
    }

    func applyRetentionPolicy() { trimHistory(); scheduleSave() }

    func retentionRemovalCount(mode: HistoryRetentionMode, limit: Int, days: Int) -> Int {
        let saved=Set(pinboards.flatMap(\.items).map(\.id))
        let cutoff=Self.retentionCutoff(daysAgo:days)
        return history.enumerated().filter { index,item in
            guard !saved.contains(item.id) else{return false}
            switch mode {
            case .itemCount:return index>=max(20,limit)
            case .timeInterval:return cutoff.map{item.createdAt < $0} == true
            }
        }.count
    }

    private static let timeRetentionSafetyCap = Int.max

    private static func retentionCutoff(daysAgo days: Int) -> Date? {
        days > 0 ? Date().addingTimeInterval(-Double(days) * 86_400) : nil
    }
    private(set) var retentionPrunedRecordNames: Set<String> = []
    func isRetentionPruned(_ recordName: String) -> Bool { retentionPrunedRecordNames.contains(recordName) }

    private func trimHistory() {
        let saved = Set(pinboards.flatMap(\.items).map(\.id))
        let cutoff = Self.retentionCutoff(daysAgo: Settings.shared.historyRetentionDays)
        let removed = history.enumerated().compactMap { index, item -> ClipItem? in
            guard !saved.contains(item.id) else { return nil }
            switch Settings.shared.historyRetentionMode {
            case .itemCount: return index >= historyLimit ? item : nil
            case .timeInterval: return cutoff.map { item.createdAt < $0 } == true ? item : nil
            }
        }
        let ids = Set(removed.map(\.id))
        history.removeAll { ids.contains($0.id) }
        retentionPrunedRecordNames.formUnion(ids.map(\.uuidString))
        if let selectedID, ids.contains(selectedID) { selectFirst() }
        reconcileMultiSelection()
    }

    /// Deletes a clip from the collection currently on screen only. A Pinboard
    /// is an independently saved collection: deleting a card from history must
    /// not erase saved copies, and deleting a pinboard copy must not touch
    /// history or other pinboards, even for legacy clips that share an id.
    /// Deleting exactly what was removed also closes an image-file leak: the
    /// old cross-container removal deleted entries under two file names but
    /// cleaned up only one of them.
    func delete(_ item: ClipItem, permanently: Bool = false) {
        delete(items: [item], permanently: permanently)
    }

    /// A deletion stays undoable for five minutes unless `permanently` is
    /// set for this one (Option was held) or the setting says so for all.
    func delete(items: [ClipItem], permanently: Bool = false) {
        let ids = Set(items.map(\.id))
        guard !ids.isEmpty else { return }
        // Captured before removal so repeated deletes walk down the list
        // instead of snapping back to the newest clip every time.
        let deletedIndex = visibleItems.firstIndex(where: { ids.contains($0.id) })
        let selectionDeleted = selectedID.map { ids.contains($0) } ?? false
        let placements: [ClipPlacement]
        switch source {
        case .history:
            placements = Self.placements(of: ids, in: history, container: .history)
            history.removeAll { ids.contains($0.id) }
        case .pinboard(let boardID):
            guard let boardIndex = pinboards.firstIndex(where: { $0.id == boardID }) else { return }
            placements = Self.placements(of: ids, in: pinboards[boardIndex].items, container: source)
            pinboards[boardIndex].items.removeAll { ids.contains($0.id) }
            for item in items where !history.contains(where: { $0.id == item.id }) {
                history.append(item)
            }
        }
        if permanently || Settings.shared.deletePermanently {
            for placement in placements { deleteImageFile(placement.item) }
        } else {
            undoStack.push(placements, at: Date())
            refreshUndoState()
        }
        multiSelectedIDs.subtract(ids)
        if multiSelectedIDs.count <= 1 { multiSelectedIDs = [] }
        if selectionDeleted {
            let remaining = visibleItems
            if let index = deletedIndex, !remaining.isEmpty {
                selectedID = remaining[min(index, remaining.count - 1)].id
            } else {
                selectFirst()
            }
            selectionAnchorID = selectedID
        }
        reconcileMultiSelection()
        scheduleSave()
    }

    func clearHistory() {
        let old = history
        history.removeAll()
        selectedID = nil
        forgetDeletions()
        for item in old { deleteImageFile(item) }
        reconcileMultiSelection()
        scheduleSave()
    }

    private static func placements(of ids: Set<UUID>, in items: [ClipItem],
                                   container: BarSource) -> [ClipPlacement] {
        items.indices.compactMap { index in
            guard ids.contains(items[index].id) else { return nil }
            return ClipPlacement(container: container,
                                 index: index,
                                 item: items[index],
                                 predecessorID: index > 0 ? items[index - 1].id : nil,
                                 successorID: index + 1 < items.count ? items[index + 1].id : nil)
        }
    }

    /// Puts the newest deletion back where it was, every clip of a bulk
    /// delete at once, while its five-minute window is open.
    @discardableResult
    func undoLastDelete() -> Bool {
        refreshUndoState()
        guard let deletion = undoStack.pop(at: Date()) else { return false }
        var restored: [UUID] = []
        for placement in deletion.placements.sorted(by: { $0.index < $1.index }) {
            switch placement.container {
            case .history:
                if restore(placement, into: &history) { restored.append(placement.item.id) }
            case .pinboard(let boardID):
                guard let i = pinboards.firstIndex(where: { $0.id == boardID }) else {
                    deleteImageFile(placement.item)
                    continue
                }
                if restore(placement, into: &pinboards[i].items) { restored.append(placement.item.id) }
            }
        }
        refreshUndoState()
        if let id = restored.first(where: { id in visibleItems.contains(where: { $0.id == id }) }) {
            selectedID = id
            selectionAnchorID = id
        }
        reconcileMultiSelection()
        scheduleSave()
        return true
    }

    /// A clip that came back by other means in the meantime (copied again,
    /// or synced in) is left as it is rather than doubled.
    private func restore(_ placement: ClipPlacement, into items: inout [ClipItem]) -> Bool {
        let item = placement.item
        if items.contains(where: { $0.id == item.id || $0.sameContent(as: item) }) {
            deleteImageFile(item)
            return false
        }
        let restored = independentCopy(of: item, createdAt: item.createdAt)
        items.insert(restored, at: placement.restorationIndex(in: items))
        return true
    }

    /// Drops deletions whose window has closed, releasing the image files
    /// they kept, and arms a timer for the next one so the Undo button
    /// retires on time.
    private func refreshUndoState() {
        let now = Date()
        for deletion in undoStack.removeExpired(at: now) {
            for placement in deletion.placements { deleteImageFile(placement.item) }
        }
        hasUndoableDeletion = !undoStack.isEmpty
        undoExpirationWorkItem?.cancel()
        undoExpirationWorkItem = nil
        guard let expiration = undoStack.nextExpiration else { return }
        let work = DispatchWorkItem { [weak self] in self?.refreshUndoState() }
        undoExpirationWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, expiration.timeIntervalSince(now)),
                                      execute: work)
    }

    /// Clear History and removing a Pinboard are the moments deleted content
    /// is expected to be gone for good, so nothing stays restorable. Quitting
    /// forgets as well, since the stack does not outlive the process and the
    /// image files it kept would otherwise be orphaned.
    func forgetDeletions() {
        for deletion in undoStack.removeAll() {
            for placement in deletion.placements { deleteImageFile(placement.item) }
        }
        refreshUndoState()
    }

    @discardableResult
    func addPinboard(name: String, colorHex: String = "#5B8DEF") -> Pinboard {
        let b = Pinboard(name: name, colorHex: colorHex)
        pinboards.append(b)
        scheduleSave()
        return b
    }

    func renamePinboard(_ id: UUID, to name: String) {
        guard let i = pinboards.firstIndex(where: { $0.id == id }) else { return }
        pinboards[i].name = name
        scheduleSave()
    }

    func deletePinboard(_ id: UUID) {
        guard let i = pinboards.firstIndex(where: { $0.id == id }) else { return }
        if case .pinboard(let cur) = source, cur == id { source = .history }
        let removedItems = pinboards[i].items
        for item in removedItems where !history.contains(where: { $0.id == item.id }) { history.append(item) }
        pinboards.remove(at: i)
        forgetDeletions()
        for item in removedItems { deleteImageFile(item) }
        reconcileMultiSelection()
        scheduleSave()
    }

    func saveToPinboard(_ item: ClipItem, boardID: UUID) {
        guard let i = pinboards.firstIndex(where: { $0.id == boardID }) else { return }
        if pinboards[i].items.contains(where: { $0.id == item.id }) { return }
        pinboards[i].items.insert(item, at: 0)
        scheduleSave()
    }

    /// A copy with its own UUID and its own image file, so no two containers
    /// ever share an identity (one sync record per container) or a file.
    private func independentCopy(of item: ClipItem, createdAt: Date) -> ClipItem {
        var copy = ClipItem(
            type: item.type,
            text: item.text,
            rtfData: item.rtfData,
            htmlData: item.htmlData,
            imageFileName: item.imageFileName,
            imageHash: item.imageHash,
            fileURLs: item.fileURLs,
            colorHex: item.colorHex,
            sourceBundleID: item.sourceBundleID,
            sourceAppName: item.sourceAppName,
            customTitle: item.customTitle,
            createdAt: createdAt)
        if let dup = duplicateImageFile(item) { copy.imageFileName = dup }
        return copy
    }

    func item(withID id: UUID) -> ClipItem? {
        if let item = history.first(where: { $0.id == id }) { return item }
        return pinboards.lazy.flatMap(\.items).first(where: { $0.id == id })
    }

    @discardableResult
    func updateTextContent(_ text: String, richTextData: Data? = nil, for item: ClipItem) -> Bool {
        guard [.text, .richText, .link].contains(item.type),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let type: ClipType = richTextData != nil ? .richText : (isWebLink(text) ? .link : .text)
        return updateContent(of: item) { existing in
            var updated = existing
            updated.type = type
            updated.text = text
            updated.rtfData = richTextData
            updated.htmlData = nil
            updated.colorHex = nil
            return updated
        }
    }

    @discardableResult
    func updateColorContent(_ hex: String, for item: ClipItem) -> Bool {
        guard item.type == .color, let color = NSColor(hex: hex) else { return false }
        let normalized = color.hexString
        return updateContent(of: item) { existing in
            var updated = existing
            updated.type = .color
            updated.text = nil
            updated.rtfData = nil
            updated.htmlData = nil
            updated.colorHex = normalized
            return updated
        }
    }

    private func updateContent(of item: ClipItem, transform: (ClipItem) -> ClipItem) -> Bool {
        var changed = false
        let now = Date()

        if let i = history.firstIndex(where: { $0.id == item.id }) {
            var updated = transform(history[i])
            if updated != history[i] {
                updated.createdAt = now
                history.remove(at: i)
                history.insert(updated, at: 0)
                changed = true
            }
        }

        for b in pinboards.indices {
            guard let i = pinboards[b].items.firstIndex(where: { $0.id == item.id }) else { continue }
            var updated = transform(pinboards[b].items[i])
            if updated != pinboards[b].items[i] {
                updated.createdAt = now
                pinboards[b].items[i] = updated
                changed = true
            }
        }

        guard changed else { return false }
        retentionPrunedRecordNames.remove(item.id.uuidString)
        if selectedItem == nil { selectFirst() }
        reconcileMultiSelection()
        scheduleSave()
        return true
    }

    private func isWebLink(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.contains(" "), !value.contains("\n"),
              let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme),
              url.host != nil else { return false }
        return true
    }

    func setTitle(_ title: String, for item: ClipItem) {
        if let i = history.firstIndex(where: { $0.id == item.id }) { history[i].customTitle = title }
        for b in pinboards.indices {
            if let i = pinboards[b].items.firstIndex(where: { $0.id == item.id }) {
                pinboards[b].items[i].customTitle = title
            }
        }
        scheduleSave()
    }

    /// Also resets the anchor: a range extended after the selection jumped to
    /// the first clip must start there, not wherever the anchor was left.
    func selectFirst() {
        selectedID = visibleItems.first?.id
        selectionAnchorID = selectedID
    }

    /// Advances the content-type filter from the keyboard (⌘⇧F): All, then
    /// each type the current collection actually holds, then All again.
    func cycleTypeFilter() {
        typeFilter = ClipFilter.nextTypeFilter(after: typeFilter, available: availableTypes)
    }

    var effectiveSelectionIDs: Set<UUID> {
        if !multiSelectedIDs.isEmpty { return multiSelectedIDs }
        return selectedID.map { [$0] } ?? []
    }

    /// The effective selection in the order the strip shows it, which is the
    /// order a multi-clip paste or copy delivers it in.
    var selectedItems: [ClipItem] {
        let selection = effectiveSelectionIDs
        return visibleItems.filter { selection.contains($0.id) }
    }

    func isSelected(_ id: UUID) -> Bool {
        if multiSelectedIDs.isEmpty { return selectedID == id }
        return multiSelectedIDs.contains(id)
    }

    func select(_ id: UUID) {
        selectedID = id
        selectionAnchorID = id
        multiSelectedIDs = []
        selectionIsPointerDriven = true
    }

    func toggleSelection(_ id: UUID) {
        guard visibleItems.contains(where: { $0.id == id }) else { return }
        if multiSelectedIDs.isEmpty, let sel = selectedID, sel != id,
           visibleItems.contains(where: { $0.id == sel }) {
            multiSelectedIDs = [sel]
        }
        if multiSelectedIDs.contains(id) {
            multiSelectedIDs.remove(id)
            if selectedID == id { selectedID = multiSelectedIDs.first ?? visibleItems.first?.id }
            if selectionAnchorID == id { selectionAnchorID = selectedID }
            if multiSelectedIDs.count <= 1 { multiSelectedIDs = [] }
        } else {
            multiSelectedIDs.insert(id)
            selectedID = id
            if selectionAnchorID == nil { selectionAnchorID = id }
            if multiSelectedIDs.count == 1 { multiSelectedIDs = [] }
        }
        selectionIsPointerDriven = true
    }

    func extendSelection(to id: UUID) {
        let items = visibleItems
        guard let targetIndex = items.firstIndex(where: { $0.id == id }) else { return }
        guard let anchor = selectionAnchorID ?? selectedID,
              let anchorIndex = items.firstIndex(where: { $0.id == anchor }) else {
            select(id)
            return
        }
        let range = items[min(anchorIndex, targetIndex)...max(anchorIndex, targetIndex)]
        multiSelectedIDs = Set(range.map(\.id))
        selectedID = id
        selectionAnchorID = anchor
        if multiSelectedIDs.count <= 1 { multiSelectedIDs = [] }
        selectionIsPointerDriven = true
    }

    /// Shift-arrow: moves the free end of the selection one clip over while
    /// the anchor stays put, so the range grows away from the anchor and
    /// shrinks back toward it the way a Finder list does.
    func extendSelection(by delta: Int) {
        let items = visibleItems
        guard !items.isEmpty else { return }
        guard let id = selectedID, let idx = items.firstIndex(where: { $0.id == id }) else {
            selectFirst(); return
        }
        let next = max(0, min(items.count - 1, idx + delta))
        extendSelection(to: items[next].id)
        selectionIsPointerDriven = false
    }

    func clearMultiSelection() {
        multiSelectedIDs = []
        selectionAnchorID = selectedID
    }

    private func reconcileMultiSelection() {
        guard !multiSelectedIDs.isEmpty else { return }
        let visible = Set(visibleItems.map(\.id))
        multiSelectedIDs.formIntersection(visible)
        if multiSelectedIDs.count <= 1 { multiSelectedIDs = [] }
        if let anchor = selectionAnchorID, !visible.contains(anchor) {
            selectionAnchorID = selectedID
        }
        if let sel = selectedID, !visible.contains(sel) {
            selectedID = multiSelectedIDs.first ?? visibleItems.first?.id
        }
    }

    func prepareForBarPresentation() {
        applyRetentionPolicy()
        // Every presentation starts from the full, unfiltered history - the
        // same contract the search query follows in `AppController.showBar`.
        typeFilter = nil
        clearMultiSelection()
        barPresentationToken &+= 1
        selectFirst()
    }

    func moveSelection(by delta: Int) {
        clearMultiSelection()
        let items = visibleItems
        guard !items.isEmpty else { return }
        guard let id = selectedID, let idx = items.firstIndex(where: { $0.id == id }) else {
            selectFirst(); return
        }
        let next = max(0, min(items.count - 1, idx + delta))
        selectedID = items[next].id
        selectionAnchorID = selectedID
    }

    func imageURL(for item: ClipItem) -> URL? {
        guard let name = item.imageFileName else { return nil }
        return try? repository?.assets.url(for: name)
    }

    func loadImage(for item: ClipItem) -> NSImage? {
        guard let url = imageURL(for: item) else { return nil }
        return NSImage(contentsOf: url)
    }

    func storeImageData(_ data: Data) -> String? {
        do { return try repository?.assets.put(data) }
        catch { persistenceError = "The image could not be saved. " + error.localizedDescription; return nil }
    }

    private func duplicateImageFile(_ item: ClipItem) -> String? {
        guard let src = imageURL(for: item), FileManager.default.fileExists(atPath: src.path) else { return nil }
        let name = "\(UUID().uuidString).png"
        let dst = imagesDir.appendingPathComponent(name)
        do {
            try FileManager.default.copyItem(at: src, to: dst)
            return name
        } catch {
            return nil
        }
    }

    private func deleteImageFile(_ item: ClipItem) {
        // Assets are content-addressed and shared. Cleanup runs against committed
        // records after the Undo window, never during an optimistic UI mutation.
    }

    private func currentSnapshot() -> LibrarySnapshot {
        var records: [UUID: ClipRecord] = [:]
        let device = repository?.deviceID ?? ""
        for item in history { records[item.id] = item.record(deviceID: device, inHistory: true) }
        for item in pinboards.flatMap(\.items) where records[item.id] == nil {
            records[item.id] = item.record(deviceID: device, inHistory: false)
        }
        return LibrarySnapshot(clips: Array(records.values),
            packs: pinboards.enumerated().map { PackRecord(id: $0.element.id, name: $0.element.name,
                colorHex: $0.element.colorHex, position: Double($0.offset)) },
            memberships: pinboards.flatMap { board in board.items.enumerated().map {
                PackMembership(packID: board.id, clipID: $0.element.id, position: Double($0.offset))
            } }, retention: RetentionPolicy(days: Settings.shared.historyRetentionMode == .timeInterval ? Settings.shared.historyRetentionDays : 0,
                count: Settings.shared.historyRetentionMode == .itemCount ? Settings.shared.historyLimit : nil))
    }

    private func scheduleSave() {
        guard let writer else { return }
        let snapshot = currentSnapshot()
        pendingWrites += 1; writeGeneration += 1; libraryVersion += 1
        let generation = writeGeneration
        writer.enqueue(snapshot) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.pendingWrites = max(0, self.pendingWrites - 1)
                switch result {
                case .success:
                    if generation == self.writeGeneration { self.persistenceError = nil }
                    NotificationCenter.default.post(name: .gumpliStoreDidSave, object: nil)
                case .failure(let error):
                    if generation == self.writeGeneration { self.persistenceError = "Changes are not saved. " + error.localizedDescription }
                }
            }
        }
    }

    func saveNow() {
        guard let writer else { return }
        do { try writer.flush() }
        catch { persistenceError = "Changes are not saved. " + error.localizedDescription }
    }

    func retrySaving() { scheduleSave() }
    func setICloudSync(_ enabled: Bool) {
        if enabled { Task { await MacSync.shared.coordinator?.start() } }
        else { MacSync.shared.coordinator?.stop() }
    }

    func deleteEverywhere(_ item: ClipItem) {
        history.removeAll { $0.id == item.id }
        for index in pinboards.indices { pinboards[index].items.removeAll { $0.id == item.id } }
        forgetDeletions(); selectFirst(); reconcileMultiSelection(); scheduleSave()
    }
    func recolorPack(_ id: UUID, hex: String) {
        guard let index = pinboards.firstIndex(where: { $0.id == id }) else { return }
        pinboards[index].colorHex = hex; scheduleSave()
    }
    func movePack(_ id: UUID, by offset: Int) {
        guard let index = pinboards.firstIndex(where: { $0.id == id }) else { return }
        let destination = min(pinboards.count - 1, max(0, index + offset))
        guard destination != index else { return }
        let board = pinboards.remove(at: index); pinboards.insert(board, at: destination); scheduleSave()
    }
    func moveClip(_ id: UUID, in boardID: UUID, by offset: Int) {
        guard let board = pinboards.firstIndex(where: { $0.id == boardID }),
              let index = pinboards[board].items.firstIndex(where: { $0.id == id }) else { return }
        let destination = min(pinboards[board].items.count - 1, max(0, index + offset))
        guard destination != index else { return }
        let item = pinboards[board].items.remove(at: index)
        pinboards[board].items.insert(item, at: destination); scheduleSave()
    }
}
