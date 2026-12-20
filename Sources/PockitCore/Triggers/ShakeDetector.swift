import CoreGraphics
import Foundation

/// Detects deliberate quick cursor shakes (back-and-forth direction reversals) during an active drag session.
/// Designed to ignore normal smooth drags across monitors while responding snappily to a quick wiggle.
public struct ShakeDetector: Sendable {
    private struct DirectionEvent: Sendable {
        let timestamp: TimeInterval
        let axis: Axis
        let sign: Int
    }

    private enum Axis: Sendable {
        case horizontal
        case vertical
    }

    private var lastAnchorPoint: CGPoint?
    private var lastHorizontalSign: Int = 0
    private var lastVerticalSign: Int = 0
    private var reversals: [DirectionEvent] = []
    private var lastTriggeredAt: TimeInterval = -.infinity
    private let cooldownSeconds: TimeInterval = 0.85

    public init() {}

    public mutating func reset() {
        lastAnchorPoint = nil
        lastHorizontalSign = 0
        lastVerticalSign = 0
        reversals.removeAll()
    }

    /// Feeds a drag pointer sample and returns true on the exact sample that completes a shake gesture.
    public mutating func ingest(
        point: CGPoint,
        timestamp: TimeInterval,
        sensitivity: ShakeSensitivity
    ) -> Bool {
        guard timestamp - lastTriggeredAt >= cooldownSeconds else {
            lastAnchorPoint = point
            return false
        }

        guard let anchor = lastAnchorPoint else {
            lastAnchorPoint = point
            return false
        }

        let dx = Double(point.x - anchor.x)
        let dy = Double(point.y - anchor.y)
        let minDistance = sensitivity.minimumSegmentDistance
        let maxSingleJump = 360.0

        // Ignore tiny jitter or huge teleport jumps (e.g. display warp).
        if abs(dx) > maxSingleJump || abs(dy) > maxSingleJump {
            reset()
            lastAnchorPoint = point
            return false
        }

        var recordedReversal = false

        if abs(dx) >= minDistance {
            let sign = dx > 0 ? 1 : -1
            if lastHorizontalSign != 0 && sign != lastHorizontalSign {
                reversals.append(DirectionEvent(timestamp: timestamp, axis: .horizontal, sign: sign))
                recordedReversal = true
            }
            lastHorizontalSign = sign
            lastAnchorPoint = point
        } else if abs(dy) >= minDistance {
            let sign = dy > 0 ? 1 : -1
            if lastVerticalSign != 0 && sign != lastVerticalSign {
                reversals.append(DirectionEvent(timestamp: timestamp, axis: .vertical, sign: sign))
                recordedReversal = true
            }
            lastVerticalSign = sign
            lastAnchorPoint = point
        }

        // Prune reversals outside the sliding time window.
        let cutoff = timestamp - sensitivity.timeWindowSeconds
        reversals.removeAll { $0.timestamp < cutoff }

        if recordedReversal && reversals.count >= sensitivity.requiredReversals {
            lastTriggeredAt = timestamp
            reset()
            return true
        }

        return false
    }
}
