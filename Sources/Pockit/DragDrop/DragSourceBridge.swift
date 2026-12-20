import AppKit
import PockitCore
import SwiftUI

/// Manages AppKit NSDraggingSession for exporting one or many ShelfItems as independent
/// file URL dragging items, strictly offering `.copy` only so original files are never moved or deleted.
@MainActor
final class ExternalDragSessionManager: NSObject, NSDraggingSource {
    var onSessionStarted: (() -> Void)?
    var onSessionEnded: ((Bool) -> Void)?

    private var retainedItems: [ShelfItem] = []

    func beginDragging(items: [ShelfItem], event: NSEvent, in sourceView: NSView) {
        guard !items.isEmpty else { return }
        retainedItems = items

        let locationInView = sourceView.convert(event.locationInWindow, from: nil)
        let totalCount = items.count
        let draggingItems: [NSDraggingItem] = items.enumerated().map { index, item in
            let draggingItem = NSDraggingItem(pasteboardWriter: item.url as NSURL)
            let baseIcon = ThumbnailCache.shared.thumbnail(for: item.url, size: CGSize(width: 96, height: 96))
            let displayIcon = (index == 0 && totalCount > 1)
                ? Self.composeBadgedDragImage(baseIcon, count: totalCount)
                : baseIcon
            let iconSize = (index == 0 && totalCount > 1)
                ? NSSize(width: 56, height: 56)
                : NSSize(width: 44, height: 44)
            // Fan multi-file thumbnails subtly for native macOS polish
            let fanOffset = CGFloat(min(index, 5)) * 5.0
            let frame = NSRect(
                x: locationInView.x - iconSize.width / 2 + fanOffset,
                y: locationInView.y - iconSize.height / 2 - fanOffset,
                width: iconSize.width,
                height: iconSize.height
            )
            draggingItem.setDraggingFrame(frame, contents: displayIcon)
            return draggingItem
        }

        onSessionStarted?()
        let session = sourceView.beginDraggingSession(with: draggingItems, event: event, source: self)
        session.draggingFormation = items.count > 1 ? .pile : .default
        session.animatesToStartingPositionsOnCancelOrFail = true
    }

    private static func composeBadgedDragImage(_ icon: NSImage, count: Int) -> NSImage {
        let canvas = NSSize(width: 56, height: 56)
        return NSImage(size: canvas, flipped: false) { _ in
            icon.draw(
                in: NSRect(x: 4, y: 4, width: 42, height: 42),
                from: .zero,
                operation: .sourceOver,
                fraction: 1.0
            )

            let label = "\(count)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .bold),
                .foregroundColor: NSColor(srgbRed: 0.06, green: 0.22, blue: 0.16, alpha: 1.0)
            ]
            let textSize = label.size(withAttributes: attrs)
            let pillW = max(22, ceil(textSize.width) + 12)
            let pillH: CGFloat = 20
            let badgeRect = NSRect(x: canvas.width - pillW - 1, y: canvas.height - pillH - 1, width: pillW, height: pillH)

            let path = NSBezierPath(roundedRect: badgeRect, xRadius: pillH / 2, yRadius: pillH / 2)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowOffset = NSSize(width: 0, height: -1)
            shadow.shadowBlurRadius = 3
            shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.28)
            shadow.set()
            NSColor(srgbRed: 0.39, green: 0.90, blue: 0.68, alpha: 1.0).setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()

            NSColor.white.withAlphaComponent(0.9).setStroke()
            path.lineWidth = 1.4
            path.stroke()

            let textPoint = NSPoint(
                x: badgeRect.midX - textSize.width / 2,
                y: badgeRect.midY - textSize.height / 2 - 0.5
            )
            label.draw(at: textPoint, withAttributes: attrs)
            return true
        }
    }

    nonisolated func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        // Strictly copy-only so dropping into Finder on the same volume NEVER moves original files.
        return .copy
    }

    nonisolated func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        let didSucceed = !operation.isEmpty
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.retainedItems.removeAll()
            self.onSessionEnded?(didSucceed)
        }
    }
}

// MARK: - SwiftUI -> AppKit Mouse Drag Bridges

struct DragHandleBridgeView<Content: View>: NSViewRepresentable {
    let onClickOnly: () -> Void
    let onBeginDrag: (NSEvent, NSView) -> Void
    @ViewBuilder let content: () -> Content

    func makeNSView(context: Context) -> DragInitiatorHostingView<Content> {
        let view = DragInitiatorHostingView(rootView: content())
        view.onClick = { _, _ in onClickOnly() }
        view.onBeginDrag = onBeginDrag
        return view
    }

    func updateNSView(_ nsView: DragInitiatorHostingView<Content>, context: Context) {
        nsView.rootView = content()
        nsView.onClick = { _, _ in onClickOnly() }
        nsView.onBeginDrag = onBeginDrag
    }
}

struct RowDragBridgeView<Content: View>: NSViewRepresentable {
    let onClick: (NSEvent.ModifierFlags, Int) -> Void
    let onBeginDrag: (NSEvent, NSView) -> Void
    @ViewBuilder let content: () -> Content

    func makeNSView(context: Context) -> DragInitiatorHostingView<Content> {
        let view = DragInitiatorHostingView(rootView: content())
        view.onClick = onClick
        view.onBeginDrag = onBeginDrag
        return view
    }

    func updateNSView(_ nsView: DragInitiatorHostingView<Content>, context: Context) {
        nsView.rootView = content()
        nsView.onClick = onClick
        nsView.onBeginDrag = onBeginDrag
    }
}

final class DragInitiatorHostingView<Content: View>: NSView {
    private let hostingView: NSHostingView<Content>
    private var mouseDownEvent: NSEvent?
    private var hasStartedDrag = false

    var onClick: ((NSEvent.ModifierFlags, Int) -> Void)?
    var onBeginDrag: ((NSEvent, NSView) -> Void)?

    var rootView: Content {
        get { hostingView.rootView }
        set { hostingView.rootView = newValue }
    }

    init(rootView: Content) {
        self.hostingView = NSHostingView(rootView: rootView)
        super.init(frame: .zero)
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        mouseDownEvent = event
        hasStartedDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !hasStartedDrag, let down = mouseDownEvent else { return }
        let dist = hypot(
            event.locationInWindow.x - down.locationInWindow.x,
            event.locationInWindow.y - down.locationInWindow.y
        )
        if dist >= 4.0 {
            hasStartedDrag = true
            onBeginDrag?(down, self)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if !hasStartedDrag, let down = mouseDownEvent {
            onClick?(event.modifierFlags, down.clickCount)
        }
        mouseDownEvent = nil
        hasStartedDrag = false
    }
}
