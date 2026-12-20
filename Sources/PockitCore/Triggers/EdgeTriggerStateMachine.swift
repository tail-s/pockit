import CoreGraphics
import Foundation

public enum DrawerPresentationState: Equatable, Sendable {
    case hidden
    case edgePeeking(screenID: String)
    case autoOpenEdge(screenID: String)
    case autoOpenShake(anchor: CGPoint, screenID: String)
    case manualOpen
    case draggingOut
}

public struct ScreenGeometry: Equatable, Sendable {
    public let id: String
    /// Full display bounds in global AppKit coordinates (origin bottom-left).
    public let frame: CGRect
    /// Visible frame excluding menu bar and Dock.
    public let visibleFrame: CGRect

    public init(id: String, frame: CGRect, visibleFrame: CGRect) {
        self.id = id
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

public enum EdgeTriggerEffect: Equatable, Sendable {
    case showPeek(screenID: String)
    case openEdgeDrawer(screenID: String)
    case openShakeDrawer(anchor: CGPoint, screenID: String)
    case openManualDrawer
    case hideDrawer
    case scheduleOpenAfter(milliseconds: Int, token: UInt64)
    case scheduleAutoHideAfter(milliseconds: Int, token: UInt64)
    case cancelScheduledTimers
}

/// Deterministic state machine governing Edge Peek -> Auto Open, Shake-to-Summon,
/// Auto-Hide hysteresis, Manual pinning, and internal drag suppression.
public struct EdgeTriggerStateMachine: Sendable {
    public static let edgeTriggerWidth: CGFloat = 14
    public static let cornerExclusionHeight: CGFloat = 64
    public static let autoHideDelayMs: Int = 450
    public static let shakeDismissDistance: CGFloat = 240

    public private(set) var state: DrawerPresentationState = .hidden
    private var timerToken: UInt64 = 0
    private var pendingAutoHideToken: UInt64?
    private var returnStateAfterDragOut: DrawerPresentationState = .manualOpen

    public init() {}

    /// Evaluates whether a global pointer location lies inside the active edge zone of a screen,
    /// respecting top/bottom 64pt corner exclusions and the screen's visible frame (Dock side).
    public static func isPointInEdgeZone(
        point: CGPoint,
        screen: ScreenGeometry,
        edge: DrawerEdge
    ) -> Bool {
        let vf = screen.visibleFrame
        guard point.y >= vf.minY + cornerExclusionHeight,
              point.y <= vf.maxY - cornerExclusionHeight else {
            return false
        }

        switch edge {
        case .right:
            let triggerMinX = vf.maxX - edgeTriggerWidth
            let triggerMaxX = screen.frame.maxX
            return point.x >= triggerMinX && point.x <= triggerMaxX
        case .left:
            let triggerMinX = screen.frame.minX
            let triggerMaxX = vf.minX + edgeTriggerWidth
            return point.x >= triggerMinX && point.x <= triggerMaxX
        }
    }

    public mutating func handleExternalDragMove(
        point: CGPoint,
        screen: ScreenGeometry?,
        drawerFrame: CGRect?,
        edge: DrawerEdge,
        edgeEnabled: Bool,
        hoverDelayMs: Int
    ) -> [EdgeTriggerEffect] {
        guard state != .draggingOut else { return [] }

        switch state {
        case .hidden:
            guard edgeEnabled, let screen,
                  Self.isPointInEdgeZone(point: point, screen: screen, edge: edge) else {
                return []
            }
            state = .edgePeeking(screenID: screen.id)
            timerToken &+= 1
            return [
                .showPeek(screenID: screen.id),
                .scheduleOpenAfter(milliseconds: hoverDelayMs, token: timerToken)
            ]

        case .edgePeeking(let activeScreenID):
            let stillInEdge = screen.map {
                $0.id == activeScreenID && Self.isPointInEdgeZone(point: point, screen: $0, edge: edge)
            } ?? false
            let inPeekDrawer = drawerFrame?.insetBy(dx: -8, dy: -8).contains(point) ?? false

            if !stillInEdge && !inPeekDrawer {
                state = .hidden
                timerToken &+= 1
                return [.cancelScheduledTimers, .hideDrawer]
            }
            return []

        case .autoOpenEdge(let activeScreenID):
            let inDrawer = drawerFrame?.insetBy(dx: -12, dy: -12).contains(point) ?? false
            let inEdge = screen.map {
                $0.id == activeScreenID && Self.isPointInEdgeZone(point: point, screen: $0, edge: edge)
            } ?? false

            if inDrawer || inEdge {
                if pendingAutoHideToken != nil {
                    pendingAutoHideToken = nil
                    timerToken &+= 1
                    return [.cancelScheduledTimers]
                }
                return []
            } else {
                if pendingAutoHideToken == nil {
                    timerToken &+= 1
                    pendingAutoHideToken = timerToken
                    return [.scheduleAutoHideAfter(milliseconds: Self.autoHideDelayMs, token: timerToken)]
                }
                return []
            }

        case .autoOpenShake(let anchor, _):
            let inDrawer = drawerFrame?.insetBy(dx: -24, dy: -24).contains(point) ?? false
            if inDrawer {
                if pendingAutoHideToken != nil {
                    pendingAutoHideToken = nil
                    timerToken &+= 1
                    return [.cancelScheduledTimers]
                }
                return []
            }
            let distance = hypot(point.x - anchor.x, point.y - anchor.y)
            if distance > Self.shakeDismissDistance && pendingAutoHideToken == nil {
                timerToken &+= 1
                pendingAutoHideToken = timerToken
                return [.scheduleAutoHideAfter(milliseconds: Self.autoHideDelayMs, token: timerToken)]
            }
            return []

        case .manualOpen, .draggingOut:
            return []
        }
    }

    public mutating func handleShakeDetected(
        at cursorPoint: CGPoint,
        screen: ScreenGeometry?,
        shakeEnabled: Bool
    ) -> [EdgeTriggerEffect] {
        guard shakeEnabled, let screen else { return [] }
        guard state == .hidden || isPeeking else { return [] }

        timerToken &+= 1
        pendingAutoHideToken = nil
        state = .autoOpenShake(anchor: cursorPoint, screenID: screen.id)
        return [
            .cancelScheduledTimers,
            .openShakeDrawer(anchor: cursorPoint, screenID: screen.id)
        ]
    }

    public mutating func handleHoverTimerFired(token: UInt64) -> [EdgeTriggerEffect] {
        guard token == timerToken, case .edgePeeking(let screenID) = state else {
            return []
        }
        state = .autoOpenEdge(screenID: screenID)
        pendingAutoHideToken = nil
        return [.openEdgeDrawer(screenID: screenID)]
    }

    public mutating func handleAutoHideTimerFired(token: UInt64) -> [EdgeTriggerEffect] {
        guard token == pendingAutoHideToken else { return [] }
        switch state {
        case .autoOpenEdge, .autoOpenShake:
            state = .hidden
            pendingAutoHideToken = nil
            return [.hideDrawer]
        default:
            return []
        }
    }

    public mutating func handleExternalDragEnded(didDropIntoPockit: Bool) -> [EdgeTriggerEffect] {
        switch state {
        case .edgePeeking:
            state = .hidden
            timerToken &+= 1
            return [.cancelScheduledTimers, .hideDrawer]
        case .autoOpenEdge, .autoOpenShake:
            timerToken &+= 1
            pendingAutoHideToken = nil
            if didDropIntoPockit {
                state = .manualOpen
                return [.cancelScheduledTimers]
            } else {
                state = .hidden
                return [.cancelScheduledTimers, .hideDrawer]
            }
        case .hidden, .manualOpen, .draggingOut:
            return []
        }
    }

    public mutating func handleDropAccepted() -> [EdgeTriggerEffect] {
        timerToken &+= 1
        pendingAutoHideToken = nil
        state = .manualOpen
        return [.cancelScheduledTimers]
    }

    public mutating func handleManualToggle() -> [EdgeTriggerEffect] {
        timerToken &+= 1
        pendingAutoHideToken = nil
        switch state {
        case .hidden, .edgePeeking:
            state = .manualOpen
            return [.cancelScheduledTimers, .openManualDrawer]
        case .autoOpenEdge, .autoOpenShake, .manualOpen:
            state = .hidden
            return [.cancelScheduledTimers, .hideDrawer]
        case .draggingOut:
            return []
        }
    }

    public mutating func handleExplicitHide() -> [EdgeTriggerEffect] {
        guard state != .draggingOut else { return [] }
        timerToken &+= 1
        pendingAutoHideToken = nil
        state = .hidden
        return [.cancelScheduledTimers, .hideDrawer]
    }

    public mutating func handleInternalDragStarted() -> [EdgeTriggerEffect] {
        returnStateAfterDragOut = (state == .hidden) ? .manualOpen : state
        timerToken &+= 1
        pendingAutoHideToken = nil
        state = .draggingOut
        return [.cancelScheduledTimers]
    }

    public mutating func handleInternalDragEnded(postDragBehavior: PostDragBehavior, didCompleteExport: Bool) -> [EdgeTriggerEffect] {
        guard state == .draggingOut else { return [] }
        if didCompleteExport && postDragBehavior == .hideDrawer {
            state = .hidden
            return [.hideDrawer]
        }
        state = (returnStateAfterDragOut == .hidden) ? .manualOpen : returnStateAfterDragOut
        return []
    }

    private var isPeeking: Bool {
        if case .edgePeeking = state { return true }
        return false
    }
}
