import AppKit
import PockitCore
import QuickLookUI

/// Coordinates native macOS Quick Look preview panel (Space / double-click) for shelf items.
@MainActor
final class QuickLookCoordinator: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private var previewURLs: [URL] = []

    var isPanelVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    func togglePreview(for items: [ShelfItem], selectedID: UUID?) {
        let validItems = items.filter { $0.availability.isUsable }
        guard !validItems.isEmpty else { return }

        if isPanelVisible {
            QLPreviewPanel.shared().orderOut(nil)
            return
        }

        previewURLs = validItems.map(\.url)
        let startIndex: Int
        if let selectedID, let idx = validItems.firstIndex(where: { $0.id == selectedID }) {
            startIndex = idx
        } else {
            startIndex = 0
        }

        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = startIndex
        panel.makeKeyAndOrderFront(nil)
    }

    func showSingle(_ item: ShelfItem) {
        guard item.availability.isUsable else { return }
        previewURLs = [item.url]
        guard let panel = QLPreviewPanel.shared() else { return }
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
        panel.makeKeyAndOrderFront(nil)
    }

    func closeIfVisible() -> Bool {
        guard isPanelVisible else { return false }
        QLPreviewPanel.shared().orderOut(nil)
        return true
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { previewURLs.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        let url: URL? = MainActor.assumeIsolated {
            guard index >= 0, index < previewURLs.count else { return nil }
            return previewURLs[index]
        }
        return url as NSURL?
    }
}
