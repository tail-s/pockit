import Foundation
import Observation

public protocol ClockProviding: Sendable {
    func now() -> Date
}

public struct SystemClock: ClockProviding {
    public init() {}
    public func now() -> Date { Date() }
}

public protocol StagedFileCleaning: Sendable {
    func removeStagedFiles(at urls: [URL])
    func cleanupSessionDirectory()
}

public struct NoopStagedFileCleaner: StagedFileCleaning {
    public init() {}
    public func removeStagedFiles(at urls: [URL]) {}
    public func cleanupSessionDirectory() {}
}

public struct PendingIngestionItem: Sendable {
    public let originalIndex: Int
    public let result: Result<ShelfItem, IngestionError>

    public init(originalIndex: Int, result: Result<ShelfItem, IngestionError>) {
        self.originalIndex = originalIndex
        self.result = result
    }
}

public enum IngestionError: Error, Sendable, Equatable {
    case unsupportedType
    case timedOut
    case unreadableFile(String)
    case stagingFailed(String)

    public var userDescription: String {
        switch self {
        case .unsupportedType: return "Unsupported item"
        case .timedOut: return "Item took too long to load"
        case .unreadableFile(let msg): return msg
        case .stagingFailed(let msg): return msg
        }
    }
}

@MainActor
@Observable
public final class ShelfStore {
    public static let maxCapacity = 100
    public static let undoWindowSeconds: TimeInterval = 5.0

    public private(set) var items: [ShelfItem] = []
    public var activeFilter: ShelfFilter = .all
    public var selectedIDs: Set<UUID> = []
    public private(set) var toast: ShelfToast?
    public private(set) var undoRecord: UndoRecord?
    public private(set) var buddyReaction: BuddyReaction = .idle
    public private(set) var reactionSequence: Int = 0
    public var isDropTargeted: Bool = false
    public var hoverNormalizedPoint: CGPoint?
    public private(set) var generation: UInt64 = 0
    public var isResolvingDrop: Bool = false
    public var preferences: AppPreferences

    public var strings: PockitStrings {
        PockitStrings(language: preferences.language)
    }

    public var fullnessTier: BuddyFullnessTier {
        BuddyFullnessTier(itemCount: items.count)
    }

    public var isNearCapacity: Bool {
        items.count >= 80
    }

    /// Up to 3 distinct paper card styles reflecting the newest items tucked inside Pocket Buddy.
    public var buddyPaperStyles: [BuddyPaperStyle] {
        guard !items.isEmpty else { return [] }
        let count = fullnessTier.visiblePaperCount
        let recent = items.suffix(count)
        return recent.map { item in
            let ext = item.url.pathExtension.lowercased()
            if ext == "zip" || ext == "tar" || ext == "gz" || ext == "7z" {
                return .archive
            }
            switch item.kind {
            case .image: return .image
            case .url: return .link
            case .file, .folder, .text: return .document
            }
        }
    }

    public var isEmpty: Bool {
        items.isEmpty
    }

    public var filteredItems: [ShelfItem] {
        items.filter { activeFilter.matches($0) }
    }

    public var fileItemCount: Int {
        items.filter(\.isFileCategory).count
    }

    public var clipboardItemCount: Int {
        items.filter(\.isClipboardCategory).count
    }

    public func count(for filter: ShelfFilter) -> Int {
        switch filter {
        case .all: return items.count
        case .files: return fileItemCount
        case .clipboard: return clipboardItemCount
        }
    }

    public func setFilter(_ filter: ShelfFilter) {
        activeFilter = filter
        let visibleIDs = Set(filteredItems.map(\.id))
        selectedIDs.formIntersection(visibleIDs)
    }

    public var duplicateNameCounts: [String: Int] {
        var counts: [String: Int] = [:]
        for item in items {
            counts[item.displayName, default: 0] += 1
        }
        return counts
    }

    public var selectedItems: [ShelfItem] {
        filteredItems.filter { selectedIDs.contains($0.id) }
    }

    private let clock: ClockProviding
    private let availabilityChecker: FileAvailabilityChecking
    private let stagedCleaner: StagedFileCleaning
    private var undoExpiryTask: Task<Void, Never>?
    private var toastClearTask: Task<Void, Never>?
    private var dismissedClipboardChangeCounts: Set<Int> = []

    public init(
        preferences: AppPreferences = AppPreferences(),
        clock: ClockProviding = SystemClock(),
        availabilityChecker: FileAvailabilityChecking = LocalFileAvailabilityChecker(),
        stagedCleaner: StagedFileCleaning = NoopStagedFileCleaner()
    ) {
        self.preferences = preferences
        self.clock = clock
        self.availabilityChecker = availabilityChecker
        self.stagedCleaner = stagedCleaner
    }

    // MARK: - Generation & Batch Ingestion

    public func beginBatchGeneration() -> UInt64 {
        generation
    }

    public func isClipboardChangeCountDismissed(_ changeCount: Int) -> Bool {
        dismissedClipboardChangeCounts.contains(changeCount)
    }

    public func notifyClipboardAlreadyDismissed() {
        triggerReaction(.duplicateBlink)
        showToast(
            ShelfToast(
                message: strings.clipboardDismissedToast,
                detail: strings.clipboardDismissedDetail,
                kind: .info
            ),
            autoHideAfter: 2.6
        )
    }

    /// Commits a resolved batch of items in their original input index order.
    /// Rejects stale generations (e.g. if the user cleared the shelf mid-drop).
    @discardableResult
    public func commitBatch(
        _ pending: [PendingIngestionItem],
        expectedGeneration: UInt64,
        clipboardChangeCount: Int? = nil
    ) -> IngestionSummary? {
        guard expectedGeneration == generation else {
            // Discard late results from cancelled generation; clean any temp files created for them.
            let staleStaged = pending.compactMap { entry -> URL? in
                if case .success(let item) = entry.result, item.source.isStagedTemporary {
                    return item.url
                }
                return nil
            }
            if !staleStaged.isEmpty {
                stagedCleaner.removeStagedFiles(at: staleStaged)
            }
            return nil
        }

        let ordered = pending.sorted { $0.originalIndex < $1.originalIndex }
        var existingKeys = Set(items.map(\.dedupKey))
        var addedItems: [ShelfItem] = []
        var duplicateCount = 0
        var overflowCount = 0
        var failedCount = 0
        var failureReasons: [String] = []
        var rejectedStagedURLs: [URL] = []

        for entry in ordered {
            switch entry.result {
            case .failure(let error):
                failedCount += 1
                failureReasons.append(error.userDescription)
            case .success(let item):
                if existingKeys.contains(item.dedupKey) {
                    duplicateCount += 1
                    if item.source.isStagedTemporary {
                        rejectedStagedURLs.append(item.url)
                    }
                    continue
                }
                if items.count + addedItems.count >= Self.maxCapacity {
                    overflowCount += 1
                    if item.source.isStagedTemporary {
                        rejectedStagedURLs.append(item.url)
                    }
                    continue
                }
                existingKeys.insert(item.dedupKey)
                let finalItem = clipboardChangeCount != nil
                    ? item.withClipboardChangeCount(clipboardChangeCount)
                    : item
                addedItems.append(finalItem)
            }
        }

        if !rejectedStagedURLs.isEmpty {
            stagedCleaner.removeStagedFiles(at: rejectedStagedURLs)
        }

        if !addedItems.isEmpty {
            items.append(contentsOf: addedItems)
            // If newly added items are hidden by the current filter tab, switch smoothly so the user sees them.
            if !addedItems.contains(where: { activeFilter.matches($0) }) {
                let allClipboard = addedItems.allSatisfy(\.isClipboardCategory)
                let allFiles = addedItems.allSatisfy(\.isFileCategory)
                if allClipboard {
                    setFilter(.clipboard)
                } else if allFiles {
                    setFilter(.files)
                } else {
                    setFilter(.all)
                }
            }
        }

        let summary = IngestionSummary(
            addedCount: addedItems.count,
            duplicateCount: duplicateCount,
            overflowCount: overflowCount,
            failedCount: failedCount,
            failureReasons: failureReasons
        )

        applyReactionAndToast(for: summary)
        return summary
    }

    /// Convenience helper for synchronously adding ready items (useful for tests and direct imports).
    @discardableResult
    public func addItems(_ newItems: [ShelfItem]) -> IngestionSummary {
        let pending = newItems.enumerated().map { idx, item in
            PendingIngestionItem(originalIndex: idx, result: .success(item))
        }
        return commitBatch(pending, expectedGeneration: generation) ?? IngestionSummary()
    }

    private func applyReactionAndToast(for summary: IngestionSummary) {
        if summary.addedCount > 0 {
            triggerReaction(.dropBounce)
            let kind: ToastKind = (summary.failedCount > 0 || summary.overflowCount > 0) ? .warning : .success
            showToast(
                ShelfToast(
                    message: strings.ingestionSummaryToast(summary),
                    detail: summary.failedCount > 0 ? strings.accessFailureDetail : nil,
                    kind: kind
                )
            )
        } else if summary.duplicateCount > 0 && summary.failedCount == 0 && summary.overflowCount == 0 {
            triggerReaction(.duplicateBlink)
            showToast(ShelfToast(message: strings.allDuplicatesToast, kind: .info))
        } else if summary.overflowCount > 0 && summary.failedCount == 0 {
            triggerReaction(.error)
            showToast(ShelfToast(message: strings.capacityReachedToast, kind: .warning))
        } else if summary.failedCount > 0 {
            triggerReaction(.error)
            showToast(
                ShelfToast(
                    message: strings.ingestionSummaryToast(summary),
                    detail: strings.accessFailureDetail,
                    kind: .error
                )
            )
        }
    }

    // MARK: - Removal, Clear & 5-Second Undo

    public func removeItem(id: UUID) {
        removeItems(ids: [id])
    }

    public func removeSelectedItems() {
        guard !selectedIDs.isEmpty else { return }
        removeItems(ids: selectedIDs)
    }

    public func removeItems(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        var removedEntries: [UndoEntry] = []
        for (idx, item) in items.enumerated() where ids.contains(item.id) {
            removedEntries.append(UndoEntry(originalIndex: idx, item: item))
        }
        guard !removedEntries.isEmpty else { return }

        finalizeExistingUndoRecordForReplacement()

        items.removeAll { ids.contains($0.id) }
        selectedIDs.subtract(ids)

        for entry in removedEntries {
            if let cc = entry.item.clipboardChangeCount {
                dismissedClipboardChangeCounts.insert(cc)
            }
        }

        let record = UndoRecord(
            entries: removedEntries,
            expiresAt: clock.now().addingTimeInterval(Self.undoWindowSeconds),
            wasFullClear: items.isEmpty
        )
        setUndoRecord(record)

        if items.isEmpty {
            activeFilter = .all
            triggerReaction(.cleared)
        }
        showToast(
            ShelfToast(
                message: strings.itemRemovedToast,
                kind: .info,
                canUndo: true
            ),
            autoHideAfter: Self.undoWindowSeconds
        )
    }

    public func clearAll() {
        // Always bump generation so in-flight drops are discarded even if currently empty.
        generation &+= 1
        isResolvingDrop = false

        guard !items.isEmpty else { return }

        finalizeExistingUndoRecordForReplacement()

        let removedEntries = items.enumerated().map { UndoEntry(originalIndex: $0.offset, item: $0.element) }
        for entry in removedEntries {
            if let cc = entry.item.clipboardChangeCount {
                dismissedClipboardChangeCounts.insert(cc)
            }
        }
        items.removeAll()
        selectedIDs.removeAll()
        activeFilter = .all

        let record = UndoRecord(
            entries: removedEntries,
            expiresAt: clock.now().addingTimeInterval(Self.undoWindowSeconds),
            wasFullClear: true
        )
        setUndoRecord(record)

        triggerReaction(.cleared)
        showToast(
            ShelfToast(
                message: strings.shelfClearedToast,
                kind: .info,
                canUndo: true
            ),
            autoHideAfter: Self.undoWindowSeconds
        )
    }

    /// Restores items from the active undo record if not expired.
    /// Preserves items added after removal, skips duplicates, and enforces the 100-item limit.
    @discardableResult
    public func performUndo() -> (restored: Int, skipped: Int)? {
        guard let record = undoRecord else { return nil }
        let now = clock.now()
        guard now <= record.expiresAt else {
            expireUndoRecordIfNeeded(at: now)
            return nil
        }

        undoExpiryTask?.cancel()
        undoExpiryTask = nil
        undoRecord = nil

        var existingKeys = Set(items.map(\.dedupKey))
        var restoredCount = 0
        var skippedCount = 0
        var unrestoreableStagedURLs: [URL] = []

        // Restore in original index order, clamping insertion index to current array bounds.
        let sortedEntries = record.entries.sorted { $0.originalIndex < $1.originalIndex }
        for entry in sortedEntries {
            if existingKeys.contains(entry.item.dedupKey) || items.count >= Self.maxCapacity {
                skippedCount += 1
                if entry.item.source.isStagedTemporary {
                    unrestoreableStagedURLs.append(entry.item.url)
                }
                continue
            }
            let targetIndex = min(entry.originalIndex, items.count)
            items.insert(entry.item, at: targetIndex)
            existingKeys.insert(entry.item.dedupKey)
            if let cc = entry.item.clipboardChangeCount {
                dismissedClipboardChangeCounts.remove(cc)
            }
            restoredCount += 1
        }

        if !unrestoreableStagedURLs.isEmpty {
            stagedCleaner.removeStagedFiles(at: unrestoreableStagedURLs)
        }

        if restoredCount > 0 {
            triggerReaction(.undoInhale)
        }
        showToast(
            ShelfToast(
                message: strings.restoredToast(restored: restoredCount, skipped: skippedCount),
                kind: skippedCount > 0 ? .warning : .success,
                canUndo: false
            )
        )
        return (restoredCount, skippedCount)
    }

    public func expireUndoRecordIfNeeded(at date: Date? = nil) {
        let now = date ?? clock.now()
        guard let record = undoRecord, now > record.expiresAt else { return }
        undoRecord = nil
        undoExpiryTask?.cancel()
        undoExpiryTask = nil
        let staged = record.stagedURLs
        if !staged.isEmpty {
            stagedCleaner.removeStagedFiles(at: staged)
        }
        if toast?.canUndo == true {
            toast = nil
        }
    }

    private func setUndoRecord(_ record: UndoRecord) {
        undoRecord = record
        undoExpiryTask?.cancel()
        let delay = max(0, record.expiresAt.timeIntervalSince(clock.now()))
        undoExpiryTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64((delay + 0.05) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.expireUndoRecordIfNeeded()
        }
    }

    private func finalizeExistingUndoRecordForReplacement() {
        undoExpiryTask?.cancel()
        undoExpiryTask = nil
        if let old = undoRecord {
            let staged = old.stagedURLs
            if !staged.isEmpty {
                stagedCleaner.removeStagedFiles(at: staged)
            }
        }
        undoRecord = nil
    }

    // MARK: - Availability Re-checking & Export Validation

    public func refreshAvailability() {
        for idx in items.indices {
            items[idx].availability = availabilityChecker.checkAvailability(for: items[idx].url)
        }
    }

    public func refreshAvailability(for itemID: UUID) {
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return }
        items[idx].availability = availabilityChecker.checkAvailability(for: items[idx].url)
    }

    /// Validates a target export set (re-checking file existence right before dragging or copying).
    /// Returns the valid items if all are ready, or nil (and displays an error toast) if any are unavailable.
    public func prepareItemsForExport(_ candidateItems: [ShelfItem]) -> [ShelfItem]? {
        guard !candidateItems.isEmpty else { return nil }
        var unavailableCount = 0
        var updatedCandidates: [ShelfItem] = []

        for candidate in candidateItems {
            let status = availabilityChecker.checkAvailability(for: candidate.url)
            if let idx = items.firstIndex(where: { $0.id == candidate.id }) {
                items[idx].availability = status
                updatedCandidates.append(items[idx])
            } else {
                var copy = candidate
                copy.availability = status
                updatedCandidates.append(copy)
            }
            if !status.isUsable {
                unavailableCount += 1
            }
        }

        if unavailableCount > 0 {
            triggerReaction(.error)
            showToast(
                ShelfToast(
                    message: strings.unavailableItemsBlocked(count: unavailableCount),
                    detail: strings.accessFailureDetail,
                    kind: .error
                )
            )
            return nil
        }
        return updatedCandidates
    }

    /// Clears items currently visible in `activeFilter` (all items on `.all`, or only files/clipboard on filtered tabs).
    public func clearActiveFilter() {
        if activeFilter == .all {
            clearAll()
        } else {
            let targetIDs = Set(filteredItems.map(\.id))
            guard !targetIDs.isEmpty else { return }
            removeItems(ids: targetIDs)
        }
    }

    /// Resolves which items should be dragged when dragging a specific row:
    /// if the row is part of a multi-selection, drags all selected items; otherwise drags just that row.
    public func itemsForRowDrag(itemID: UUID) -> [ShelfItem] {
        if selectedIDs.contains(itemID) && selectedIDs.count > 1 {
            return selectedItems
        }
        if let single = items.first(where: { $0.id == itemID }) {
            return [single]
        }
        return []
    }

    /// Resolves which items the footer drag handle / Share / ZIP actions target:
    /// multi-selected subset inside the current tab if >= 2 selected, otherwise all items in the current tab.
    public var primaryExportItems: [ShelfItem] {
        let visibleSelected = selectedItems
        if visibleSelected.count > 1 {
            return visibleSelected
        }
        return filteredItems
    }

    // MARK: - Selection Navigation

    public func selectOnly(_ id: UUID) {
        selectedIDs = [id]
    }

    public func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }

    public func selectRange(to targetID: UUID) {
        let visible = filteredItems
        guard let targetIdx = visible.firstIndex(where: { $0.id == targetID }) else { return }
        guard let anchorID = selectedIDs.first,
              let anchorIdx = visible.firstIndex(where: { $0.id == anchorID }) else {
            selectedIDs = [targetID]
            return
        }
        let lower = min(anchorIdx, targetIdx)
        let upper = max(anchorIdx, targetIdx)
        selectedIDs = Set(visible[lower...upper].map(\.id))
    }

    public func selectAll() {
        selectedIDs = Set(filteredItems.map(\.id))
    }

    public func clearSelection() {
        selectedIDs.removeAll()
    }

    public func moveSelection(delta: Int, extending: Bool = false) {
        let visible = filteredItems
        guard !visible.isEmpty else { return }
        let currentIdx: Int
        if let selected = visible.lastIndex(where: { selectedIDs.contains($0.id) }) {
            currentIdx = selected
        } else {
            let first = delta >= 0 ? 0 : visible.count - 1
            selectedIDs = [visible[first].id]
            return
        }
        let nextIdx = min(max(currentIdx + delta, 0), visible.count - 1)
        let nextID = visible[nextIdx].id
        if extending {
            selectedIDs.insert(nextID)
        } else {
            selectedIDs = [nextID]
        }
    }

    // MARK: - Reactions & Toasts

    public func triggerReaction(_ reaction: BuddyReaction) {
        buddyReaction = reaction
        reactionSequence &+= 1
    }

    public func showToast(_ newToast: ShelfToast, autoHideAfter seconds: TimeInterval = 3.2) {
        toast = newToast
        toastClearTask?.cancel()
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            if self?.toast?.id == newToast.id {
                self?.toast = nil
            }
        }
    }

    public func dismissToast() {
        toastClearTask?.cancel()
        toast = nil
    }

    public func cleanupOnAppTerminate() {
        generation &+= 1
        undoExpiryTask?.cancel()
        toastClearTask?.cancel()
        stagedCleaner.cleanupSessionDirectory()
    }
}
