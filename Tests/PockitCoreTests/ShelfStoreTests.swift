import Foundation
import Testing
@testable import PockitCore

final class FakeClock: ClockProviding, @unchecked Sendable {
    var current: Date
    init(start: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        self.current = start
    }
    func now() -> Date { current }
    func advance(by seconds: TimeInterval) { current = current.addingTimeInterval(seconds) }
}

final class StubAvailabilityChecker: FileAvailabilityChecking, @unchecked Sendable {
    var statusByPath: [String: FileAvailability] = [:]

    func checkAvailability(for url: URL) -> FileAvailability {
        statusByPath[url.path(percentEncoded: false)] ?? .ready
    }

    func makeLocalShelfItem(for url: URL) -> Result<ShelfItem, IngestionError> {
        let status = checkAvailability(for: url)
        if status == .missing {
            return .failure(.unreadableFile("Missing"))
        }
        return .success(
            ShelfItem(
                url: url,
                dedupKey: DedupKeyBuilder.makeLocalFileKey(for: url),
                displayName: url.lastPathComponent,
                parentDirectoryName: url.deletingLastPathComponent().lastPathComponent,
                kind: .file,
                source: .localFile,
                availability: status
            )
        )
    }
}

final class SpyStagedCleaner: StagedFileCleaning, @unchecked Sendable {
    var removedURLs: [URL] = []
    var sessionCleaned = false

    func removeStagedFiles(at urls: [URL]) {
        removedURLs.append(contentsOf: urls)
    }

    func cleanupSessionDirectory() {
        sessionCleaned = true
    }
}

@MainActor
struct ShelfStoreTests {
    private func makeItem(path: String, source: ShelfItemSource = .localFile, dedupKey: String? = nil) -> ShelfItem {
        let url = URL(fileURLWithPath: path)
        return ShelfItem(
            url: url,
            dedupKey: dedupKey ?? DedupKeyBuilder.makeLocalFileKey(for: url),
            displayName: url.lastPathComponent,
            parentDirectoryName: url.deletingLastPathComponent().lastPathComponent,
            kind: .file,
            source: source,
            availability: .ready
        )
    }

    @Test("T02: Deduplicates same path while keeping same-name files from different folders")
    func deduplicationAndSameNameDifferentFolders() {
        let store = ShelfStore()
        let a1 = makeItem(path: "/tmp/FolderA/report.pdf")
        let a2 = makeItem(path: "/tmp/FolderA/./report.pdf") // same lexical path
        let b1 = makeItem(path: "/tmp/FolderB/report.pdf")   // same filename, different folder

        let summary = store.addItems([a1, a2, b1])

        #expect(summary.addedCount == 2)
        #expect(summary.duplicateCount == 1)
        #expect(store.items.count == 2)
        #expect(store.items.map(\.parentDirectoryName) == ["FolderA", "FolderB"])
        #expect(store.duplicateNameCounts["report.pdf"] == 2)
    }

    @Test("T02b: Preserves case in dedup keys")
    func dedupKeyPreservesCase() {
        let k1 = DedupKeyBuilder.makeLocalFileKey(for: URL(fileURLWithPath: "/tmp/Doc.txt"))
        let k2 = DedupKeyBuilder.makeLocalFileKey(for: URL(fileURLWithPath: "/tmp/doc.txt"))
        #expect(k1 != k2)
    }

    @Test("T03: Preserves original input order even when async items resolve out of order")
    func asyncOutOfOrderPreservesInputOrder() async {
        let checker = StubAvailabilityChecker()
        let staging = StagingStorage(sessionID: "test-\(UUID().uuidString)")
        defer { staging.cleanupSessionDirectory() }
        let resolver = DropResolver(timeoutSeconds: 2.0, availabilityChecker: checker, stagingStorage: staging)

        let payloads: [DropPayload] = [
            .asyncTask {
                try? await Task.sleep(nanoseconds: 120_000_000)
                return .success(.fileURL(URL(fileURLWithPath: "/tmp/A.txt")))
            },
            .asyncTask {
                try? await Task.sleep(nanoseconds: 60_000_000)
                return .success(.fileURL(URL(fileURLWithPath: "/tmp/B.txt")))
            },
            .asyncTask {
                return .success(.fileURL(URL(fileURLWithPath: "/tmp/C.txt")))
            }
        ]

        let resolved = await resolver.resolve(payloads: payloads)
        let store = ShelfStore(availabilityChecker: checker)
        let gen = store.beginBatchGeneration()
        let summary = store.commitBatch(resolved, expectedGeneration: gen)

        #expect(summary?.addedCount == 3)
        #expect(store.items.map(\.displayName) == ["A.txt", "B.txt", "C.txt"])
    }

    @Test("T06: Enforces 100-item cap and rejects stale batches after clearAll")
    func capacityCapAndGenerationCancellation() {
        let store = ShelfStore()
        let initial = (0..<99).map { makeItem(path: "/tmp/file-\($0).txt") }
        store.addItems(initial)
        #expect(store.items.count == 99)

        // Add 3 new + 1 duplicate -> only 1 new should fit
        let batch = [
            makeItem(path: "/tmp/file-0.txt"),   // duplicate
            makeItem(path: "/tmp/new-1.txt"),    // fits (100th)
            makeItem(path: "/tmp/new-2.txt"),    // overflow
            makeItem(path: "/tmp/new-3.txt")     // overflow
        ]
        let summary = store.addItems(batch)
        #expect(summary.addedCount == 1)
        #expect(summary.duplicateCount == 1)
        #expect(summary.overflowCount == 2)
        #expect(store.items.count == 100)
        #expect(store.items.last?.displayName == "new-1.txt")

        // Generation cancellation: begin batch, clearAll, then commit stale batch
        let staleGen = store.beginBatchGeneration()
        store.clearAll()
        #expect(store.items.isEmpty)

        let lateCommit = store.commitBatch(
            [PendingIngestionItem(originalIndex: 0, result: .success(makeItem(path: "/tmp/late.txt")))],
            expectedGeneration: staleGen
        )
        #expect(lateCommit == nil)
        #expect(store.items.isEmpty)
    }

    @Test("T10: 5-second undo preserves items added after clear, avoids duplicates, and expires cleanly")
    func undoPreservesNewItemsAndExpires() {
        let clock = FakeClock()
        let cleaner = SpyStagedCleaner()
        let store = ShelfStore(clock: clock, stagedCleaner: cleaner)

        let a = makeItem(path: "/tmp/a.txt")
        let b = makeItem(path: "/tmp/staged.png", source: .stagedImage, dedupKey: "image:hash1")
        store.addItems([a, b])

        store.clearAll()
        #expect(store.items.isEmpty)
        #expect(store.undoRecord != nil)

        // Add a new item and a duplicate of `a` before undoing
        let c = makeItem(path: "/tmp/c.txt")
        let dupA = makeItem(path: "/tmp/a.txt")
        store.addItems([c, dupA])

        clock.advance(by: 3.0) // Within 5 seconds
        let result = store.performUndo()
        #expect(result?.restored == 1) // `b` restored
        #expect(result?.skipped == 1)  // `a` skipped as duplicate
        #expect(store.items.count == 3) // c, dupA, b

        // Now clear again and let undo expire past 5 seconds
        store.clearAll()
        clock.advance(by: 5.5)
        let expiredResult = store.performUndo()
        #expect(expiredResult == nil)
        #expect(store.items.isEmpty)
        #expect(cleaner.removedURLs.contains(b.url))
    }

    @Test("T12: Export validation blocks batch when any file is missing, while allowing valid single row")
    func exportValidationBlocksMissingFiles() {
        let checker = StubAvailabilityChecker()
        let store = ShelfStore(availabilityChecker: checker)

        let good = makeItem(path: "/tmp/good.pdf")
        let broken = makeItem(path: "/tmp/broken.pdf")
        store.addItems([good, broken])

        // Simulate external deletion of broken.pdf
        checker.statusByPath["/tmp/broken.pdf"] = .missing

        let batchExport = store.prepareItemsForExport(store.items)
        #expect(batchExport == nil)
        #expect(store.items[1].availability == .missing)

        let singleExport = store.prepareItemsForExport([store.items[0]])
        #expect(singleExport?.count == 1)
        #expect(singleExport?.first?.id == good.id)
    }

    @Test("T14: Resolver times out hung provider while keeping fast items")
    func resolverTimesOutSlowProvider() async {
        let checker = StubAvailabilityChecker()
        let staging = StagingStorage(sessionID: "timeout-\(UUID().uuidString)")
        defer { staging.cleanupSessionDirectory() }
        let resolver = DropResolver(timeoutSeconds: 0.15, availabilityChecker: checker, stagingStorage: staging)

        let payloads: [DropPayload] = [
            .fileURL(URL(fileURLWithPath: "/tmp/fast.txt")),
            .asyncTask {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                return .success(.fileURL(URL(fileURLWithPath: "/tmp/slow.txt")))
            }
        ]

        let resolved = await resolver.resolve(payloads: payloads)
        #expect(resolved.count == 2)
        if case .success(let first) = resolved[0].result {
            #expect(first.displayName == "fast.txt")
        } else {
            Issue.record("Expected fast item to succeed")
        }
        if case .failure(let err) = resolved[1].result {
            #expect(err == .timedOut)
        } else {
            Issue.record("Expected slow item to time out")
        }
    }

    @Test("Dismissed clipboard changeCount stays ignored until Undo or a newer copy")
    func dismissedClipboardChangeCountTracking() {
        let store = ShelfStore()
        let gen = store.beginBatchGeneration()
        let item = makeItem(path: "/tmp/clip.png", source: .stagedImage, dedupKey: "image:clip")
        _ = store.commitBatch(
            [PendingIngestionItem(originalIndex: 0, result: .success(item))],
            expectedGeneration: gen,
            clipboardChangeCount: 42
        )
        #expect(store.items.count == 1)
        #expect(!store.isClipboardChangeCountDismissed(42))

        // Remove item -> changeCount 42 becomes dismissed; newer copy 43 is NOT dismissed
        store.removeItem(id: store.items[0].id)
        #expect(store.isClipboardChangeCountDismissed(42))
        #expect(!store.isClipboardChangeCountDismissed(43))

        // Undo restores the item and un-dismisses 42
        _ = store.performUndo()
        #expect(store.items.count == 1)
        #expect(!store.isClipboardChangeCountDismissed(42))

        // ClearAll dismisses 42 again
        store.clearAll()
        #expect(store.isClipboardChangeCountDismissed(42))
    }

    @Test("Localization resolves Korean, English, and Japanese accurately")
    func trilingualLocalization() {
        let ko = PockitStrings(language: .korean)
        let en = PockitStrings(language: .english)
        let ja = PockitStrings(language: .japanese)
        let sysJa = PockitStrings(language: .system, preferredLanguages: ["ja-JP", "en-US"])

        #expect(ko.dragAllLabel(count: 3) == "모두 끌기 (3)")
        #expect(en.dragAllLabel(count: 3) == "Drag all (3)")
        #expect(ja.dragAllLabel(count: 3) == "すべてドラッグ (3)")
        #expect(sysJa.resolved == .japanese)
        #expect(sysJa.emptyTitle == ja.emptyTitle)
    }

    @Test("ShelfPersistence stores only local file URLs and wipes cleanly when disabled")
    func shelfPersistenceLifecycle() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pockit-persist-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let persistence = ShelfPersistence(directory: dir)
        let localItem = makeItem(path: "/tmp/doc.pdf", source: .localFile)
        let stagedItem = makeItem(path: "/tmp/staged.png", source: .stagedImage, dedupKey: "image:abc")

        persistence.save(items: [localItem, stagedItem])
        let loaded = persistence.loadURLs()
        #expect(loaded.count == 1)
        #expect(loaded[0].path(percentEncoded: false) == "/tmp/doc.pdf")

        persistence.clearSavedFile()
        #expect(persistence.loadURLs().isEmpty)
    }

    @Test("Buddy fullness, near-capacity sweat trigger, content-aware paper styles, and undo inhale")
    func buddyStatesAndPaperStyles() {
        let store = ShelfStore()
        let img = ShelfItem(url: URL(fileURLWithPath: "/tmp/pic.png"), dedupKey: "f1", displayName: "pic.png", kind: .image)
        let link = ShelfItem(url: URL(fileURLWithPath: "/tmp/site.webloc"), dedupKey: "f2", displayName: "site.webloc", kind: .url)
        let zip = ShelfItem(url: URL(fileURLWithPath: "/tmp/pack.zip"), dedupKey: "f3", displayName: "pack.zip", kind: .file)

        store.addItems([img, link, zip])
        #expect(store.buddyPaperStyles == [.archive]) // tier 1 (1..3 items) -> 1 visible card (newest)
        #expect(!store.isNearCapacity)

        // Add up to 80 items -> triggers near-capacity sweat indicator
        let extra = (0..<77).map { makeItem(path: "/tmp/extra-\($0).txt") }
        store.addItems(extra)
        #expect(store.items.count == 80)
        #expect(store.isNearCapacity)

        store.clearAll()
        _ = store.performUndo()
        #expect(store.buddyReaction == .undoInhale)
    }

    @Test("AppPreferences decodes older saved JSON cleanly with safe defaults")
    func backwardCompatiblePreferencesDecoding() throws {
        let legacyJSON = """
        {
            "drawerEdge": "left",
            "edgeAutoOpenEnabled": true,
            "edgeHoverDelayMs": 200,
            "shakeToSummonEnabled": true,
            "shakeSensitivity": "high",
            "postDragBehavior": "keepItems",
            "buddyMotionEnabled": true,
            "idleBlinkEnabled": true,
            "launchAtLogin": false,
            "language": "korean",
            "hasCompletedFirstLaunch": true
        }
        """
        let decoded = try JSONDecoder().decode(AppPreferences.self, from: Data(legacyJSON.utf8))
        #expect(decoded.drawerEdge == .left)
        #expect(decoded.language == .korean)
        #expect(decoded.showMenuBarCount == false)
        #expect(decoded.persistShelfAcrossLaunches == false)
        #expect(decoded.autoCollectScreenshots == false)
        #expect(decoded.downloadDraggedWebImageURLs == true)
    }

    @Test("ShelfFilter partitions files vs clipboard cleanly, scopes export & clear, and auto-switches on drop")
    func shelfFilterBehavior() {
        let store = ShelfStore()
        let pdf = ShelfItem(url: URL(fileURLWithPath: "/tmp/doc.pdf"), dedupKey: "f-pdf", displayName: "doc.pdf", kind: .file, source: .localFile)
        let zip = ShelfItem(url: URL(fileURLWithPath: "/tmp/pack.zip"), dedupKey: "z-1", displayName: "pack.zip", kind: .file, source: .stagedImage)
        let clipImg = ShelfItem(url: URL(fileURLWithPath: "/tmp/shot.png"), dedupKey: "i-1", displayName: "shot.png", kind: .image, source: .stagedImage)
        let clipText = ShelfItem(
            url: URL(fileURLWithPath: "/tmp/note.txt"),
            dedupKey: "t-1",
            displayName: "note.txt",
            kind: .text,
            source: .stagedSnippet(kind: .plainText, previewText: "hello", originalURL: nil)
        )

        store.addItems([pdf, zip, clipImg, clipText])
        #expect(store.count(for: .all) == 4)
        #expect(store.count(for: .files) == 2)      // pdf + zip
        #expect(store.count(for: .clipboard) == 2)  // clipImg + clipText

        // Switch to Files tab -> primaryExportItems excludes clipboard items
        store.setFilter(.files)
        #expect(store.filteredItems.map(\.displayName) == ["doc.pdf", "pack.zip"])
        #expect(store.primaryExportItems.map(\.displayName) == ["doc.pdf", "pack.zip"])

        // Adding a clipboard item while viewing Files auto-switches to Clipboard so the user sees it immediately
        let clipLink = ShelfItem(
            url: URL(fileURLWithPath: "/tmp/link.webloc"),
            dedupKey: "u-1",
            displayName: "link.webloc",
            kind: .url,
            source: .stagedSnippet(kind: .webURL, previewText: "https://example.com", originalURL: URL(string: "https://example.com"))
        )
        store.addItems([clipLink])
        #expect(store.activeFilter == .clipboard)
        #expect(store.filteredItems.count == 3)

        // Clearing Clipboard tab leaves Files intact and supports Undo
        store.clearActiveFilter()
        #expect(store.count(for: .clipboard) == 0)
        #expect(store.count(for: .files) == 2)

        _ = store.performUndo()
        #expect(store.count(for: .clipboard) == 3)
        #expect(store.count(for: .all) == 5)
    }
}
