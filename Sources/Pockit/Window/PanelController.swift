import AppKit
import Observation
import PockitCore
import SwiftUI

/// Custom borderless floating NSPanel that accepts key events on click (for keyboard shortcuts)
/// without stealing focus when summoned passively by edge/shake auto-open.
final class PockitPanel: NSPanel {
    var onKeyDown: ((NSEvent) -> Bool)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func keyDown(with event: NSEvent) {
        if onKeyDown?(event) == true {
            return
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if onKeyDown?(event) == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class PanelController: NSObject {
    private let store: ShelfStore
    private let stagingStorage: StagingStorage
    private let dropResolver: DropResolver
    private let dragSessionManager = ExternalDragSessionManager()
    private let quickLook = QuickLookCoordinator()
    private let dragMonitor: DragMonitor

    private var mainPanel: PockitPanel?
    private var mainHostingView: NSHostingView<ShelfView>?
    private var peekPanel: NSPanel?
    private var peekHostingView: NSHostingView<PeekView>?

    private var isInternalDragActive = false
    private var isVisible = false
    private var lastAnchorScreenID: String?
    private var lastShakeAnchor: CGPoint?
    private var lastPeekOriginFrame: NSRect?
    private var screenObserver: NSObjectProtocol?

    var onVisibilityChanged: ((Bool) -> Void)?
    var onOpenSettings: (() -> Void)?

    private static let emptySize = CGSize(width: 300, height: 304)
    private static let populatedSize = CGSize(width: 320, height: 424)
    private static let edgeMargin: CGFloat = 16

    init(
        store: ShelfStore,
        stagingStorage: StagingStorage,
        dragMonitor: DragMonitor
    ) {
        self.store = store
        self.stagingStorage = stagingStorage
        self.dropResolver = DropResolver(timeoutSeconds: 5.0, stagingStorage: stagingStorage)
        self.dragMonitor = dragMonitor
        super.init()

        setupDragSessionCallbacks()
        setupDragMonitorBindings()
        observeScreenChanges()
        observeEmptyStateForSizing()
    }

    private func observeEmptyStateForSizing() {
        withObservationTracking {
            _ = store.isEmpty
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.syncPanelSizeIfVisible()
                self.observeEmptyStateForSizing()
            }
        }
    }

    func teardown() {
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }
        hideAll()
    }

    var isPanelVisible: Bool { isVisible }

    // MARK: - Setup

    private func setupDragSessionCallbacks() {
        dragSessionManager.onSessionStarted = { [weak self] in
            guard let self else { return }
            self.isInternalDragActive = true
            self.store.triggerReaction(.draggingOut)
            self.dragMonitor.notifyInternalDragStarted()
        }

        dragSessionManager.onSessionEnded = { [weak self] didSucceed in
            guard let self else { return }
            self.isInternalDragActive = false
            self.dragMonitor.notifyInternalDragEnded(didCompleteExport: didSucceed)
            if didSucceed {
                self.store.triggerReaction(.exportHappy)
                if self.store.preferences.postDragBehavior == .clearItems {
                    self.store.clearAll()
                    self.syncPanelSizeIfVisible()
                }
            } else {
                self.store.triggerReaction(.idle)
            }
        }
    }

    private func setupDragMonitorBindings() {
        dragMonitor.currentDrawerFrameProvider = { [weak self] in
            guard let self else { return nil }
            if let main = self.mainPanel, main.isVisible {
                return main.frame
            }
            if let peek = self.peekPanel, peek.isVisible {
                return peek.frame
            }
            return nil
        }

        dragMonitor.onEffect = { [weak self] effect in
            guard let self else { return }
            switch effect {
            case .showPeek(let screenID):
                self.showPeek(onScreenID: screenID)
            case .openEdgeDrawer(let screenID):
                self.lastPeekOriginFrame = self.peekPanel?.isVisible == true ? self.peekPanel?.frame : nil
                self.hidePeek()
                self.showMainDrawer(onScreenID: screenID, shakeAnchor: nil, activateForKeyboard: false)
            case .openShakeDrawer(let anchor, let screenID):
                self.lastPeekOriginFrame = nil
                self.hidePeek()
                self.showMainDrawer(onScreenID: screenID, shakeAnchor: anchor, activateForKeyboard: false)
            case .openManualDrawer:
                self.lastPeekOriginFrame = nil
                self.hidePeek()
                let pointerScreenID = DragMonitor.screenGeometry(containing: NSEvent.mouseLocation)?.id
                self.showMainDrawer(onScreenID: pointerScreenID, shakeAnchor: nil, activateForKeyboard: true)
            case .hideDrawer:
                self.lastPeekOriginFrame = nil
                self.hideAll()
            case .scheduleOpenAfter, .scheduleAutoHideAfter, .cancelScheduledTimers:
                break
            }
        }
    }

    private func observeScreenChanges() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.clampVisiblePanelToScreens()
            }
        }
    }

    // MARK: - Public Controls

    func toggleDrawer() {
        dragMonitor.manualToggle()
    }

    func showManually() {
        if !isVisible {
            dragMonitor.manualToggle()
        } else if let panel = mainPanel {
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func hideDrawer() {
        _ = quickLook.closeIfVisible()
        dragMonitor.explicitHide()
    }

    func pasteFromClipboard() {
        let changeCount = NSPasteboard.general.changeCount
        if store.isClipboardChangeCountDismissed(changeCount) {
            if !isVisible {
                showManually()
            }
            store.notifyClipboardAlreadyDismissed()
            return
        }

        let payloads = ClipboardImporter.readPayloadsFromGeneralPasteboard()
        guard !payloads.isEmpty else {
            store.showToast(ShelfToast(message: store.strings.clipboardEmptyToast, kind: .info), autoHideAfter: 2.2)
            return
        }
        if !isVisible {
            showManually()
        }
        ingestPayloads(payloads, fromDrop: false, clipboardChangeCount: changeCount)
    }

    func ingestLocalFiles(_ urls: [URL], isScreenshotAutoCollect: Bool = false) {
        guard !urls.isEmpty else { return }
        let payloads = urls.map { DropPayload.fileURL($0) }
        let expectedGen = store.beginBatchGeneration()

        Task { [weak self] in
            guard let self else { return }
            let resolved = await self.dropResolver.resolve(payloads: payloads)
            let summary = self.store.commitBatch(resolved, expectedGeneration: expectedGen)
            if isScreenshotAutoCollect, let summary, summary.addedCount > 0 {
                self.store.showToast(
                    ShelfToast(message: self.store.strings.screenshotCollectedToast, kind: .success),
                    autoHideAfter: 2.6
                )
            }
            self.syncPanelSizeIfVisible()
        }
    }

    func copyPrimaryItemsToClipboard() {
        let candidates = store.primaryExportItems
        guard let valid = store.prepareItemsForExport(candidates) else { return }
        ClipboardImporter.copyItemsToPasteboard(valid)
        store.showToast(ShelfToast(message: store.strings.copiedToClipboardToast, kind: .success), autoHideAfter: 2.2)
    }

    func repositionForEdgeChange() {
        guard isVisible, lastShakeAnchor == nil else { return }
        let targetScreen = lastAnchorScreenID.flatMap(DragMonitor.nsScreen(for:)) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = targetScreen, let panel = mainPanel else { return }
        let frame = computeEdgeFrame(size: targetPanelSize(on: screen), on: screen, edge: store.preferences.drawerEdge)
        panel.animator().setFrame(frame, display: true)
    }

    // MARK: - Panel Construction

    private func ensureMainPanel() -> PockitPanel {
        if let existing = mainPanel {
            return existing
        }

        let panel = PockitPanel(
            contentRect: NSRect(origin: .zero, size: Self.emptySize),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.animationBehavior = .utilityWindow

        panel.onKeyDown = { [weak self] event in
            self?.handleKeyDown(event) ?? false
        }

        let container = DropTargetContainerView(frame: NSRect(origin: .zero, size: Self.emptySize))
        container.stagingStorage = stagingStorage
        container.isInternalDragActive = { [weak self] in
            self?.isInternalDragActive ?? false
        }
        container.shouldDownloadWebImageURLs = { [weak self] in
            self?.store.preferences.downloadDraggedWebImageURLs ?? true
        }
        container.onHoverChanged = { [weak self] hovering, normalizedPt in
            guard let self else { return }
            self.store.isDropTargeted = hovering
            self.store.hoverNormalizedPoint = normalizedPt
        }
        container.onPayloadsDropped = { [weak self] payloads in
            self?.ingestPayloads(payloads, fromDrop: true)
        }

        let hosting = NSHostingView(rootView: makeShelfView())
        hosting.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: container.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        panel.contentView = container
        self.mainPanel = panel
        self.mainHostingView = hosting
        return panel
    }

    private func ensurePeekPanel() -> NSPanel {
        if let existing = peekPanel {
            return existing
        }

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 60, height: 90),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false

        let container = DropTargetContainerView(frame: NSRect(x: 0, y: 0, width: 62, height: 92))
        container.stagingStorage = stagingStorage
        container.isInternalDragActive = { [weak self] in
            self?.isInternalDragActive ?? false
        }
        container.shouldDownloadWebImageURLs = { [weak self] in
            self?.store.preferences.downloadDraggedWebImageURLs ?? true
        }
        container.onHoverChanged = { [weak self] hovering, _ in
            guard let self, hovering else { return }
            if let screenID = self.lastAnchorScreenID {
                self.lastPeekOriginFrame = self.peekPanel?.frame
                self.hidePeek()
                self.showMainDrawer(onScreenID: screenID, shakeAnchor: nil, activateForKeyboard: false)
            }
        }
        container.onPayloadsDropped = { [weak self] payloads in
            guard let self else { return }
            self.hidePeek()
            self.showMainDrawer(onScreenID: self.lastAnchorScreenID, shakeAnchor: nil, activateForKeyboard: false)
            self.ingestPayloads(payloads, fromDrop: true)
        }

        let hosting = NSHostingView(rootView: PeekView(store: store, edge: store.preferences.drawerEdge))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: container.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        panel.contentView = container
        self.peekPanel = panel
        self.peekHostingView = hosting
        return panel
    }

    private func makeShelfView() -> ShelfView {
        ShelfView(
            store: store,
            isPanelVisible: isVisible,
            actions: ShelfViewActions(
                onHide: { [weak self] in self?.hideDrawer() },
                onPasteClipboard: { [weak self] in self?.pasteFromClipboard() },
                onCopyItems: { [weak self] items in
                    guard let self, let valid = self.store.prepareItemsForExport(items) else { return }
                    ClipboardImporter.copyItemsToPasteboard(valid)
                    self.store.showToast(ShelfToast(message: self.store.strings.copiedToClipboardToast, kind: .success), autoHideAfter: 2.0)
                },
                onCopyStagedItem: { [weak self] item in
                    guard let self, let valid = self.store.prepareItemsForExport([item]), let first = valid.first else { return }
                    ClipboardImporter.copyStagedItemToPasteboard(first)
                    self.store.showToast(ShelfToast(message: self.store.strings.copiedToClipboardToast, kind: .success), autoHideAfter: 2.0)
                },
                onRevealInFinder: { item in
                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                },
                onQuickLook: { [weak self] item in
                    self?.quickLook.showSingle(item)
                },
                onBeginExternalDrag: { [weak self] items, event, sourceView in
                    guard let self, let valid = self.store.prepareItemsForExport(items) else { return }
                    self.dragSessionManager.beginDragging(items: valid, event: event, in: sourceView)
                },
                onShareItems: { [weak self] items, anchorView in
                    guard let self, let valid = self.store.prepareItemsForExport(items) else { return }
                    BatchActions.presentSharePicker(for: valid, relativeTo: anchorView)
                },
                onCompressToZip: { [weak self] items in
                    self?.compressItemsToZip(items)
                },
                onOpenSettings: { [weak self] in
                    self?.onOpenSettings?()
                }
            )
        )
    }

    private func compressItemsToZip(_ candidateItems: [ShelfItem]) {
        guard let valid = store.prepareItemsForExport(candidateItems) else { return }
        let expectedGen = store.beginBatchGeneration()
        store.isResolvingDrop = true

        Task { [weak self] in
            guard let self else { return }
            let result = await BatchActions.createZipArchive(from: valid, in: self.stagingStorage)
            self.store.isResolvingDrop = false
            switch result {
            case .success(let zipItem):
                _ = self.store.commitBatch(
                    [PendingIngestionItem(originalIndex: 0, result: .success(zipItem))],
                    expectedGeneration: expectedGen
                )
                self.store.selectOnly(zipItem.id)
                self.store.showToast(
                    ShelfToast(message: self.store.strings.zipCreatedToast, kind: .success),
                    autoHideAfter: 2.8
                )
                self.syncPanelSizeIfVisible()
            case .failure:
                self.store.triggerReaction(.error)
                self.store.showToast(
                    ShelfToast(message: self.store.strings.zipFailedToast, kind: .error),
                    autoHideAfter: 3.0
                )
            }
        }
    }

    // MARK: - Presentation & Positioning

    private func showPeek(onScreenID screenID: String) {
        lastAnchorScreenID = screenID
        guard let screen = DragMonitor.nsScreen(for: screenID) else { return }
        let edge = store.preferences.drawerEdge
        let panel = ensurePeekPanel()
        peekHostingView?.rootView = PeekView(store: store, edge: edge)

        let vf = screen.visibleFrame
        let size = CGSize(width: 60, height: 90)
        let pointerY = NSEvent.mouseLocation.y
        let clampedY = min(max(pointerY - size.height / 2, vf.minY + 48), vf.maxY - size.height - 48)
        let targetX = edge == .right ? (vf.maxX - size.width) : vf.minX
        let offscreenX = edge == .right ? vf.maxX : (vf.minX - size.width)

        panel.setFrame(NSRect(x: offscreenX, y: clampedY, width: size.width, height: size.height), display: false)
        panel.alphaValue = 0.0
        panel.orderFrontRegardless()

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !store.preferences.buddyMotionEnabled
        if reduceMotion {
            panel.setFrameOrigin(NSPoint(x: targetX, y: clampedY))
            panel.alphaValue = 1.0
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().setFrameOrigin(NSPoint(x: targetX, y: clampedY))
                panel.animator().alphaValue = 1.0
            }
        }
    }

    private func hidePeek() {
        peekPanel?.orderOut(nil)
    }

    private func showMainDrawer(onScreenID screenID: String?, shakeAnchor: CGPoint?, activateForKeyboard: Bool) {
        store.refreshAvailability()
        let screen = screenID.flatMap(DragMonitor.nsScreen(for:)) ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }

        lastAnchorScreenID = DragMonitor.screenID(for: screen)
        lastShakeAnchor = shakeAnchor

        let panel = ensureMainPanel()
        isVisible = true
        mainHostingView?.rootView = makeShelfView()
        onVisibilityChanged?(true)

        let size = targetPanelSize(on: screen)
        let targetFrame: NSRect
        if let anchor = shakeAnchor {
            targetFrame = computeShakeFrame(size: size, anchor: anchor, on: screen)
        } else {
            targetFrame = computeEdgeFrame(size: size, on: screen, edge: store.preferences.drawerEdge)
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !store.preferences.buddyMotionEnabled
        if reduceMotion {
            panel.setFrame(targetFrame, display: true)
            panel.alphaValue = 1.0
            presentPanel(panel, activateForKeyboard: activateForKeyboard)
        } else {
            var startFrame: NSRect
            if let peekFrame = lastPeekOriginFrame, shakeAnchor == nil {
                // Morph-expand smoothly right from the Peek pill position
                startFrame = NSRect(
                    x: store.preferences.drawerEdge == .right
                        ? (peekFrame.maxX - targetFrame.width * 0.65)
                        : peekFrame.minX,
                    y: min(max(peekFrame.midY - targetFrame.height * 0.35, screen.visibleFrame.minY + 12), screen.visibleFrame.maxY - targetFrame.height * 0.7 - 12),
                    width: targetFrame.width * 0.65,
                    height: targetFrame.height * 0.65
                )
            } else {
                startFrame = targetFrame
                if shakeAnchor == nil {
                    startFrame.origin.x += (store.preferences.drawerEdge == .right ? 26 : -26)
                } else {
                    startFrame.origin.y -= 10
                }
            }
            lastPeekOriginFrame = nil
            panel.setFrame(startFrame, display: true)
            panel.alphaValue = 0.0
            presentPanel(panel, activateForKeyboard: activateForKeyboard)

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
                panel.animator().setFrame(targetFrame, display: true)
                panel.animator().alphaValue = 1.0
            }
        }
    }

    private func presentPanel(_ panel: PockitPanel, activateForKeyboard: Bool) {
        if activateForKeyboard {
            panel.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        } else {
            // Non-activating order front preserves focus in Finder/Mail/Browser during drags.
            panel.orderFrontRegardless()
        }
    }

    private func hideAll() {
        hidePeek()
        guard let panel = mainPanel else {
            isVisible = false
            onVisibilityChanged?(false)
            return
        }

        isVisible = false
        store.isDropTargeted = false
        store.hoverNormalizedPoint = nil
        mainHostingView?.rootView = makeShelfView()
        onVisibilityChanged?(false)

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !store.preferences.buddyMotionEnabled
        if reduceMotion || !panel.isVisible {
            panel.orderOut(nil)
        } else {
            var endFrame = panel.frame
            if lastShakeAnchor == nil {
                endFrame.origin.x += (store.preferences.drawerEdge == .right ? 18 : -18)
            }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().setFrame(endFrame, display: true)
                panel.animator().alphaValue = 0.0
            }, completionHandler: { [weak self] in
                Task { @MainActor [weak self] in
                    guard let self, !self.isVisible else { return }
                    self.mainPanel?.orderOut(nil)
                    self.mainPanel?.alphaValue = 1.0
                }
            })
        }
    }

    private func syncPanelSizeIfVisible() {
        guard isVisible, let panel = mainPanel else { return }
        let screen = panel.screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return }
        let desired = targetPanelSize(on: screen)
        guard abs(panel.frame.width - desired.width) > 1 || abs(panel.frame.height - desired.height) > 1 else {
            return
        }

        let newFrame: NSRect
        if let anchor = lastShakeAnchor {
            newFrame = computeShakeFrame(size: desired, anchor: anchor, on: screen)
        } else {
            newFrame = computeEdgeFrame(size: desired, on: screen, edge: store.preferences.drawerEdge)
        }

        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || !store.preferences.buddyMotionEnabled
        if reduceMotion {
            panel.setFrame(newFrame, display: true)
        } else {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                panel.animator().setFrame(newFrame, display: true)
            }
        }
    }

    private func targetPanelSize(on screen: NSScreen) -> CGSize {
        let base = store.isEmpty ? Self.emptySize : Self.populatedSize
        let maxHeight = max(260, screen.visibleFrame.height * 0.78)
        let maxWidth = max(260, screen.visibleFrame.width - 32)
        return CGSize(width: min(base.width, maxWidth), height: min(base.height, maxHeight))
    }

    private func computeEdgeFrame(size: CGSize, on screen: NSScreen, edge: DrawerEdge) -> NSRect {
        let vf = screen.visibleFrame
        let x: CGFloat
        switch edge {
        case .right:
            x = vf.maxX - size.width - Self.edgeMargin
        case .left:
            x = vf.minX + Self.edgeMargin
        }
        let y = vf.midY - size.height / 2
        return NSRect(x: round(x), y: round(y), width: size.width, height: size.height)
    }

    private func computeShakeFrame(size: CGSize, anchor: CGPoint, on screen: NSScreen) -> NSRect {
        let vf = screen.visibleFrame
        // Place slightly beside cursor so the user can drop naturally without losing sight of cursor.
        var x = anchor.x + 28
        if x + size.width > vf.maxX - 12 {
            x = anchor.x - size.width - 28
        }
        x = min(max(x, vf.minX + 12), vf.maxX - size.width - 12)
        var y = anchor.y - size.height * 0.5
        y = min(max(y, vf.minY + 12), vf.maxY - size.height - 12)
        return NSRect(x: round(x), y: round(y), width: size.width, height: size.height)
    }

    private func clampVisiblePanelToScreens() {
        guard isVisible, let panel = mainPanel else { return }
        let onAnyScreen = NSScreen.screens.contains { $0.visibleFrame.intersects(panel.frame) }
        if !onAnyScreen, let fallback = NSScreen.main ?? NSScreen.screens.first {
            let newFrame = computeEdgeFrame(size: targetPanelSize(on: fallback), on: fallback, edge: store.preferences.drawerEdge)
            panel.setFrame(newFrame, display: true)
            lastAnchorScreenID = DragMonitor.screenID(for: fallback)
            lastShakeAnchor = nil
        }
    }

    // MARK: - Ingestion Pipeline

    private func ingestPayloads(_ payloads: [DropPayload], fromDrop: Bool, clipboardChangeCount: Int? = nil) {
        if fromDrop {
            dragMonitor.notifyDropAccepted()
        }
        let expectedGen = store.beginBatchGeneration()
        store.isResolvingDrop = true

        Task { [weak self] in
            guard let self else { return }
            let resolved = await self.dropResolver.resolve(payloads: payloads)
            self.store.isResolvingDrop = false
            _ = self.store.commitBatch(
                resolved,
                expectedGeneration: expectedGen,
                clipboardChangeCount: clipboardChangeCount
            )
            self.syncPanelSizeIfVisible()
        }
    }

    // MARK: - Keyboard Shortcuts (When Panel Focused)

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Command shortcuts
        if flags.contains(.command), let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "v":
                pasteFromClipboard()
                return true
            case "c":
                copyPrimaryItemsToClipboard()
                return true
            case "a":
                store.selectAll()
                return true
            case "z":
                if store.performUndo() != nil {
                    syncPanelSizeIfVisible()
                }
                return true
            case ",":
                onOpenSettings?()
                return true
            case "1":
                store.setFilter(.all)
                return true
            case "2":
                store.setFilter(.files)
                return true
            case "3":
                store.setFilter(.clipboard)
                return true
            default:
                break
            }
        }

        switch event.keyCode {
        case 53: // Esc
            if quickLook.closeIfVisible() {
                return true
            }
            hideDrawer()
            return true

        case 49: // Space -> Quick Look
            let visible = store.filteredItems
            guard !visible.isEmpty else { return false }
            let primaryID = store.selectedItems.first?.id ?? visible.first?.id
            quickLook.togglePreview(for: visible, selectedID: primaryID)
            return true

        case 126: // Up arrow
            store.moveSelection(delta: -1, extending: flags.contains(.shift))
            return true

        case 125: // Down arrow
            store.moveSelection(delta: 1, extending: flags.contains(.shift))
            return true

        case 51, 117: // Backspace / Forward Delete
            guard !store.selectedIDs.isEmpty else { return false }
            store.removeSelectedItems()
            syncPanelSizeIfVisible()
            return true

        default:
            return false
        }
    }
}
