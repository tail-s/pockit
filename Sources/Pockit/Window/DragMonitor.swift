import AppKit
import PockitCore

/// Passively watches system mouse-drag events without requiring Accessibility permission
/// and without placing click-blocking windows along screen edges.
/// Activates only when `NSPasteboard(name: .drag)` actually carries a supported file/image drag.
@MainActor
final class DragMonitor {
    private let dragPasteboard = NSPasteboard(name: .drag)
    private var globalMonitor: Any?
    private var localMonitor: Any?

    private var lastObservedDragChangeCount: Int
    private var activeExternalSupportedDrag = false
    private var didDropIntoPockitDuringSession = false
    private var isInternalDragRunning = false

    private var stateMachine = EdgeTriggerStateMachine()
    private var shakeDetector = ShakeDetector()
    private var openTimerTask: Task<Void, Never>?
    private var autoHideTimerTask: Task<Void, Never>?

    var preferencesProvider: () -> AppPreferences
    var currentDrawerFrameProvider: () -> CGRect?
    var onEffect: ((EdgeTriggerEffect) -> Void)?

    init(preferencesProvider: @escaping () -> AppPreferences) {
        self.preferencesProvider = preferencesProvider
        self.currentDrawerFrameProvider = { nil }
        self.lastObservedDragChangeCount = NSPasteboard(name: .drag).changeCount
    }

    func start() {
        stop()
        lastObservedDragChangeCount = dragPasteboard.changeCount

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            let type = event.type
            Task { @MainActor [weak self] in
                self?.handleMouseEvent(type: type)
            }
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            let type = event.type
            Task { @MainActor [weak self] in
                self?.handleMouseEvent(type: type)
            }
            return event
        }
    }

    func stop() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        cancelTimers()
    }

    // MARK: - Explicit State Transitions from Panel / UI

    func manualToggle() {
        apply(stateMachine.handleManualToggle())
    }

    func explicitHide() {
        apply(stateMachine.handleExplicitHide())
    }

    func notifyDropAccepted() {
        didDropIntoPockitDuringSession = true
        apply(stateMachine.handleDropAccepted())
    }

    func notifyInternalDragStarted() {
        isInternalDragRunning = true
        activeExternalSupportedDrag = false
        shakeDetector.reset()
        apply(stateMachine.handleInternalDragStarted())
    }

    func notifyInternalDragEnded(didCompleteExport: Bool) {
        isInternalDragRunning = false
        lastObservedDragChangeCount = dragPasteboard.changeCount
        let behavior = preferencesProvider().postDragBehavior
        apply(stateMachine.handleInternalDragEnded(postDragBehavior: behavior, didCompleteExport: didCompleteExport))
    }

    var currentState: DrawerPresentationState {
        stateMachine.state
    }

    // MARK: - Event Handling

    private func handleMouseEvent(type: NSEvent.EventType) {
        guard !isInternalDragRunning else { return }

        switch type {
        case .leftMouseDragged:
            let currentChangeCount = dragPasteboard.changeCount
            if currentChangeCount != lastObservedDragChangeCount {
                lastObservedDragChangeCount = currentChangeCount
                activeExternalSupportedDrag = DropTargetContainerView.pasteboardContainsSupportedDrag(dragPasteboard)
                didDropIntoPockitDuringSession = false
                shakeDetector.reset()
            }

            guard activeExternalSupportedDrag else { return }

            let prefs = preferencesProvider()
            let pointer = NSEvent.mouseLocation
            let screen = Self.screenGeometry(containing: pointer)

            // 1. Check Shake-to-Summon first (if enabled)
            if prefs.shakeToSummonEnabled {
                let now = ProcessInfo.processInfo.systemUptime
                if shakeDetector.ingest(point: pointer, timestamp: now, sensitivity: prefs.shakeSensitivity) {
                    apply(stateMachine.handleShakeDetected(at: pointer, screen: screen, shakeEnabled: true))
                    return
                }
            }

            // 2. Check Screen Edge Peek / Auto-Open / Exit Hysteresis
            let effects = stateMachine.handleExternalDragMove(
                point: pointer,
                screen: screen,
                drawerFrame: currentDrawerFrameProvider(),
                edge: prefs.drawerEdge,
                edgeEnabled: prefs.edgeAutoOpenEnabled,
                hoverDelayMs: prefs.edgeHoverDelayMs
            )
            apply(effects)

        case .leftMouseUp:
            guard activeExternalSupportedDrag else { return }
            activeExternalSupportedDrag = false
            shakeDetector.reset()
            let dropped = didDropIntoPockitDuringSession
            didDropIntoPockitDuringSession = false
            apply(stateMachine.handleExternalDragEnded(didDropIntoPockit: dropped))

        default:
            break
        }
    }

    private func apply(_ effects: [EdgeTriggerEffect]) {
        for effect in effects {
            switch effect {
            case .cancelScheduledTimers:
                cancelTimers()
            case .scheduleOpenAfter(let ms, let token):
                openTimerTask?.cancel()
                openTimerTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(max(10, ms)) * 1_000_000)
                    guard !Task.isCancelled, let self else { return }
                    let next = self.stateMachine.handleHoverTimerFired(token: token)
                    self.apply(next)
                }
            case .scheduleAutoHideAfter(let ms, let token):
                autoHideTimerTask?.cancel()
                autoHideTimerTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(max(10, ms)) * 1_000_000)
                    guard !Task.isCancelled, let self else { return }
                    let next = self.stateMachine.handleAutoHideTimerFired(token: token)
                    self.apply(next)
                }
            default:
                onEffect?(effect)
            }
        }
    }

    private func cancelTimers() {
        openTimerTask?.cancel()
        openTimerTask = nil
        autoHideTimerTask?.cancel()
        autoHideTimerTask = nil
    }

    // MARK: - Multi-Monitor Geometry Helpers

    static func screenID(for screen: NSScreen) -> String {
        if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return num.stringValue
        }
        return "\(Int(screen.frame.origin.x))x\(Int(screen.frame.origin.y))"
    }

    static func screenGeometry(containing point: CGPoint) -> ScreenGeometry? {
        let match = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen = match else { return nil }
        return ScreenGeometry(
            id: screenID(for: screen),
            frame: screen.frame,
            visibleFrame: screen.visibleFrame
        )
    }

    static func nsScreen(for id: String) -> NSScreen? {
        NSScreen.screens.first { screenID(for: $0) == id } ?? NSScreen.main ?? NSScreen.screens.first
    }
}
