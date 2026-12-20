import AppKit
import PockitCore

/// Manages the macOS menu bar item with a crisp monochrome Pocket Buddy template silhouette.
/// Left-click immediately toggles the shelf; right-click opens the context menu.
@MainActor
final class StatusBarController: NSObject {
    private let statusItem: NSStatusItem
    private let store: ShelfStore

    var isDrawerVisible: Bool = false
    var onToggleDrawer: (() -> Void)?
    var onPasteClipboard: (() -> Void)?
    var onCopyAll: (() -> Void)?
    var onClearAll: (() -> Void)?
    var onCheckForUpdates: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onQuit: (() -> Void)?

    init(store: ShelfStore) {
        self.store = store
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleStatusButtonClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageOnly
        }
        refreshAppearance()
    }

    func refreshAppearance() {
        guard let button = statusItem.button else { return }
        let count = store.items.count
        button.image = Self.makeMenuBarIcon(hasItems: count > 0)
        if store.preferences.showMenuBarCount && count > 0 {
            button.imagePosition = .imageLeading
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.labelColor
            ]
            button.attributedTitle = NSAttributedString(string: " \(count)", attributes: attrs)
        } else {
            button.imagePosition = .imageOnly
            button.title = ""
        }
        button.toolTip = store.strings.menuBarAccessibilityLabel(count: count)
        button.setAccessibilityLabel(store.strings.menuBarAccessibilityLabel(count: count))
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            onToggleDrawer?()
            return
        }

        let isRightClick = event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))

        if isRightClick {
            presentContextMenu(from: sender)
        } else {
            onToggleDrawer?()
        }
    }

    private func presentContextMenu(from button: NSStatusBarButton) {
        let strings = store.strings
        let menu = NSMenu()

        let toggleTitle = isDrawerVisible ? strings.hideDrawer : strings.openDrawer
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(menuToggle), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let pasteItem = NSMenuItem(title: strings.pasteFromClipboard, action: #selector(menuPaste), keyEquivalent: "v")
        pasteItem.target = self
        menu.addItem(pasteItem)

        if !store.isEmpty {
            let copyItem = NSMenuItem(title: strings.copyAllFiles, action: #selector(menuCopyAll), keyEquivalent: "c")
            copyItem.target = self
            menu.addItem(copyItem)

            let clearItem = NSMenuItem(title: strings.clearShelfMenu, action: #selector(menuClearAll), keyEquivalent: "")
            clearItem.target = self
            menu.addItem(clearItem)
        }

        menu.addItem(.separator())

        if onCheckForUpdates != nil {
            let updateItem = NSMenuItem(title: strings.checkForUpdatesMenu, action: #selector(menuCheckForUpdates), keyEquivalent: "")
            updateItem.target = self
            menu.addItem(updateItem)
        }

        let settingsItem = NSMenuItem(title: strings.settings, action: #selector(menuSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(title: strings.quitApp, action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuToggle() { onToggleDrawer?() }
    @objc private func menuPaste() { onPasteClipboard?() }
    @objc private func menuCopyAll() { onCopyAll?() }
    @objc private func menuClearAll() { onClearAll?() }
    @objc private func menuCheckForUpdates() { onCheckForUpdates?() }
    @objc private func menuSettings() { onOpenSettings?() }
    @objc private func menuQuit() { onQuit?() }

    // MARK: - Monochrome Template Menu Bar Icon (18x18pt)

    private static func makeMenuBarIcon(hasItems: Bool) -> NSImage {
        let size = NSSize(width: 19, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let color = NSColor.labelColor.cgColor

            // When occupied, draw a tiny folded sheet peeking out above the pocket
            if hasItems {
                let sheet = CGMutablePath()
                sheet.move(to: CGPoint(x: 5.2, y: 10.2))
                sheet.addLine(to: CGPoint(x: 5.2, y: 15.2))
                sheet.addQuadCurve(to: CGPoint(x: 6.4, y: 16.4), control: CGPoint(x: 5.2, y: 16.4))
                sheet.addLine(to: CGPoint(x: 10.6, y: 16.4))
                sheet.addLine(to: CGPoint(x: 13.0, y: 14.0))
                sheet.addLine(to: CGPoint(x: 13.0, y: 10.2))
                sheet.closeSubpath()

                ctx.saveGState()
                ctx.addPath(sheet)
                ctx.setStrokeColor(color)
                ctx.setLineWidth(1.35)
                ctx.setLineJoin(.round)
                ctx.strokePath()
                ctx.restoreGState()
            }

            // Pocket Buddy rounded pouch outline
            let pouch = CGMutablePath()
            pouch.move(to: CGPoint(x: 3.1, y: 10.6))
            // Scooped mouth lip
            pouch.addCurve(
                to: CGPoint(x: 15.1, y: 10.6),
                control1: CGPoint(x: 6.4, y: 8.6),
                control2: CGPoint(x: 11.8, y: 8.6)
            )
            // Right cheek -> bottom -> left cheek
            pouch.addCurve(
                to: CGPoint(x: 16.2, y: 5.0),
                control1: CGPoint(x: 16.2, y: 8.8),
                control2: CGPoint(x: 16.6, y: 6.8)
            )
            pouch.addCurve(
                to: CGPoint(x: 9.1, y: 1.8),
                control1: CGPoint(x: 15.7, y: 2.6),
                control2: CGPoint(x: 12.6, y: 1.8)
            )
            pouch.addCurve(
                to: CGPoint(x: 2.0, y: 5.0),
                control1: CGPoint(x: 5.6, y: 1.8),
                control2: CGPoint(x: 2.5, y: 2.6)
            )
            pouch.addCurve(
                to: CGPoint(x: 3.1, y: 10.6),
                control1: CGPoint(x: 1.6, y: 6.8),
                control2: CGPoint(x: 2.0, y: 8.8)
            )
            pouch.closeSubpath()

            ctx.addPath(pouch)
            ctx.setStrokeColor(color)
            ctx.setLineWidth(1.5)
            ctx.setLineJoin(.round)
            ctx.strokePath()

            // Two signature oval eyes inside the pouch
            ctx.setFillColor(color)
            ctx.fillEllipse(in: CGRect(x: 6.35, y: 4.55, width: 1.55, height: 2.3))
            ctx.fillEllipse(in: CGRect(x: 10.30, y: 4.55, width: 1.55, height: 2.3))

            // Small status dot on top-right when shelf has items
            if hasItems {
                ctx.fillEllipse(in: CGRect(x: 15.4, y: 13.6, width: 3.1, height: 3.1))
            }

            return true
        }
        image.isTemplate = true
        return image
    }
}
