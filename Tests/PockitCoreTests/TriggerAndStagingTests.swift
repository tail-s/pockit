import CoreGraphics
import Foundation
import Testing
@testable import PockitCore

struct TriggerAndStagingTests {
    private let mainScreen = ScreenGeometry(
        id: "main",
        frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
        visibleFrame: CGRect(x: 0, y: 40, width: 1512, height: 918)
    )

    @Test("T08: Edge Peek -> Auto Open after 180ms -> Auto Hide after 450ms exit, but manual stays open")
    func edgeStateMachineLifecycle() {
        var sm = EdgeTriggerStateMachine()

        // Top corner (within 64pt exclusion) should NOT trigger
        let cornerEffects = sm.handleExternalDragMove(
            point: CGPoint(x: 1510, y: 940),
            screen: mainScreen,
            drawerFrame: nil,
            edge: .right,
            edgeEnabled: true,
            hoverDelayMs: 180
        )
        #expect(cornerEffects.isEmpty)
        #expect(sm.state == .hidden)

        // Middle right edge triggers peek + 180ms timer
        let enterEffects = sm.handleExternalDragMove(
            point: CGPoint(x: 1508, y: 500),
            screen: mainScreen,
            drawerFrame: nil,
            edge: .right,
            edgeEnabled: true,
            hoverDelayMs: 180
        )
        #expect(sm.state == .edgePeeking(screenID: "main"))
        guard case .scheduleOpenAfter(let ms, let openToken) = enterEffects.last else {
            Issue.record("Expected scheduled open timer")
            return
        }
        #expect(ms == 180)

        // Fire hover timer -> autoOpenEdge
        let openEffects = sm.handleHoverTimerFired(token: openToken)
        #expect(openEffects == [.openEdgeDrawer(screenID: "main")])
        #expect(sm.state == .autoOpenEdge(screenID: "main"))

        // Leave drawer & edge -> schedules 450ms auto-hide
        let drawerRect = CGRect(x: 1176, y: 300, width: 320, height: 424)
        let exitEffects = sm.handleExternalDragMove(
            point: CGPoint(x: 800, y: 500),
            screen: mainScreen,
            drawerFrame: drawerRect,
            edge: .right,
            edgeEnabled: true,
            hoverDelayMs: 180
        )
        guard case .scheduleAutoHideAfter(let hideMs, let hideToken) = exitEffects.first else {
            Issue.record("Expected auto-hide timer")
            return
        }
        #expect(hideMs == 450)

        // Re-enter drawer cancels auto-hide
        let reenterEffects = sm.handleExternalDragMove(
            point: CGPoint(x: 1250, y: 450),
            screen: mainScreen,
            drawerFrame: drawerRect,
            edge: .right,
            edgeEnabled: true,
            hoverDelayMs: 180
        )
        #expect(reenterEffects == [.cancelScheduledTimers])
        #expect(sm.handleAutoHideTimerFired(token: hideToken).isEmpty)

        // Leave again and let auto-hide fire
        let exit2 = sm.handleExternalDragMove(
            point: CGPoint(x: 500, y: 500),
            screen: mainScreen,
            drawerFrame: drawerRect,
            edge: .right,
            edgeEnabled: true,
            hoverDelayMs: 180
        )
        if case .scheduleAutoHideAfter(_, let hideToken2) = exit2.first {
            let hideEffects = sm.handleAutoHideTimerFired(token: hideToken2)
            #expect(hideEffects == [.hideDrawer])
            #expect(sm.state == .hidden)
        }

        // Manual toggle opens and stays open when pointer leaves
        _ = sm.handleManualToggle()
        #expect(sm.state == .manualOpen)
        let manualMoveEffects = sm.handleExternalDragMove(
            point: CGPoint(x: 200, y: 200),
            screen: mainScreen,
            drawerFrame: drawerRect,
            edge: .right,
            edgeEnabled: true,
            hoverDelayMs: 180
        )
        #expect(manualMoveEffects.isEmpty)
        #expect(sm.state == .manualOpen)
    }

    @Test("Internal drag suppresses edge auto-open and respects postDragBehavior")
    func internalDragSuppression() {
        var sm = EdgeTriggerStateMachine()
        _ = sm.handleManualToggle()
        _ = sm.handleInternalDragStarted()
        #expect(sm.state == .draggingOut)

        let ignored = sm.handleExternalDragMove(
            point: CGPoint(x: 1510, y: 500),
            screen: mainScreen,
            drawerFrame: nil,
            edge: .right,
            edgeEnabled: true,
            hoverDelayMs: 180
        )
        #expect(ignored.isEmpty)

        let hideEffects = sm.handleInternalDragEnded(postDragBehavior: .hideDrawer, didCompleteExport: true)
        #expect(hideEffects == [.hideDrawer])
        #expect(sm.state == .hidden)
    }

    @Test("ShakeDetector ignores smooth linear drag and detects deliberate rapid wiggle")
    func shakeDetectionAccuracy() {
        var detector = ShakeDetector()

        // Smooth drag from left to right across screen -> should never trigger
        var triggeredDuringSmooth = false
        for step in 0..<20 {
            let point = CGPoint(x: Double(step * 45), y: 400)
            if detector.ingest(point: point, timestamp: Double(step) * 0.03, sensitivity: .medium) {
                triggeredDuringSmooth = true
            }
        }
        #expect(!triggeredDuringSmooth)

        // Rapid back-and-forth wiggle -> should trigger on 3rd reversal
        detector.reset()
        let wiggleSamples: [(CGFloat, TimeInterval)] = [
            (500, 1.00),
            (560, 1.05), // +
            (490, 1.11), // - (reversal 1)
            (565, 1.18), // + (reversal 2)
            (485, 1.25)  // - (reversal 3 -> trigger!)
        ]

        var triggeredAt: TimeInterval?
        for (x, ts) in wiggleSamples {
            if detector.ingest(point: CGPoint(x: x, y: 400), timestamp: ts, sensitivity: .medium) {
                triggeredAt = ts
            }
        }
        #expect(triggeredAt == 1.25)
    }

    @Test("StagingStorage saves web images & links, deduplicates by hash, and cleans up safely")
    func stagingStorageLifecycle() {
        let storage = StagingStorage(sessionID: "unit-\(UUID().uuidString)")
        defer { storage.cleanupSessionDirectory() }

        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01, 0x02])
        let r1 = storage.stageImage(data: fakePNG, fileExtension: "png", suggestedName: "hero")
        let r2 = storage.stageImage(data: fakePNG, fileExtension: "png", suggestedName: "hero-copy")

        guard case .success(let item1) = r1, case .success(let item2) = r2 else {
            Issue.record("Expected staged images to succeed")
            return
        }
        #expect(item1.dedupKey == item2.dedupKey)
        #expect(FileManager.default.fileExists(atPath: item1.url.path(percentEncoded: false)))

        let linkRes = storage.stageWebURL(URL(string: "https://example.com/docs")!, title: "Example Docs")
        guard case .success(let linkItem) = linkRes else {
            Issue.record("Expected web URL staging to succeed")
            return
        }
        #expect(linkItem.displayName == "Example Docs.webloc")
        #expect(FileManager.default.fileExists(atPath: linkItem.url.path(percentEncoded: false)))

        storage.removeStagedFiles(at: [item1.url, linkItem.url])
        #expect(!FileManager.default.fileExists(atPath: item1.url.path(percentEncoded: false)))
        #expect(!FileManager.default.fileExists(atPath: linkItem.url.path(percentEncoded: false)))
    }

    @Test("StagingStorage refuses to delete files in sibling directories sharing a path prefix")
    func stagingStoragePrefixBoundarySafety() throws {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("pockit-sec-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: base) }

        let storage = StagingStorage(baseDirectory: base, sessionID: "sess")
        let siblingDir = base.appendingPathComponent("sess-sibling", isDirectory: true)
        try FileManager.default.createDirectory(at: siblingDir, withIntermediateDirectories: true)
        let protectedFile = siblingDir.appendingPathComponent("important.txt")
        try Data("keep".utf8).write(to: protectedFile)

        storage.removeStagedFiles(at: [protectedFile])
        #expect(FileManager.default.fileExists(atPath: protectedFile.path(percentEncoded: false)))
    }
}
