import AppKit
import PockitCore
import UniformTypeIdentifiers

private final class UncheckedSendableBox<T>: @unchecked Sendable {
    let value: T
    init(value: T) { self.value = value }
}

/// Full-surface AppKit drop target hosting any SwiftUI view.
/// Supports local file/folder drops, web image drags (file promises & raw image data),
/// and reports normalized hover coordinates so Pocket Buddy's eyes follow dragged items.
final class DropTargetContainerView: NSView {
    private static let jpegType = NSPasteboard.PasteboardType("public.jpeg")
    private static let webpType = NSPasteboard.PasteboardType("org.webmproject.webp")

    var onHoverChanged: ((Bool, CGPoint?) -> Void)?
    var onPayloadsDropped: (([DropPayload]) -> Void)?
    var stagingStorage: StagingStorage?
    var isInternalDragActive: (() -> Bool)?
    var shouldDownloadWebImageURLs: (() -> Bool)?

    private let promiseQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "com.pockit.file-promise-queue"
        q.maxConcurrentOperationCount = 4
        return q
    }()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        registerDropTypes()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        registerDropTypes()
    }

    private func registerDropTypes() {
        var types: [NSPasteboard.PasteboardType] = [
            .fileURL,
            .png,
            .tiff,
            Self.jpegType,
            Self.webpType,
            .URL
        ]
        types.append(contentsOf: NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) })
        registerForDraggedTypes(types)
    }

    static func pasteboardContainsSupportedDrag(_ pasteboard: NSPasteboard) -> Bool {
        if pasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) {
            return true
        }
        if pasteboard.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil) {
            return true
        }
        let imageTypes: Set<NSPasteboard.PasteboardType> = [.png, .tiff, jpegType, webpType]
        if let available = pasteboard.types, !imageTypes.isDisjoint(with: available) {
            return true
        }
        return false
    }

    private func normalizedPoint(for draggingInfo: NSDraggingInfo) -> CGPoint {
        let local = convert(draggingInfo.draggingLocation, from: nil)
        guard bounds.width > 0, bounds.height > 0 else { return CGPoint(x: 0.5, y: 0.5) }
        let nx = min(max(local.x / bounds.width, 0), 1)
        // Flip Y for SwiftUI coordinate space (0 top, 1 bottom)
        let ny = min(max(1.0 - (local.y / bounds.height), 0), 1)
        return CGPoint(x: nx, y: ny)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isInternalDragActive?() == true {
            return []
        }
        guard Self.pasteboardContainsSupportedDrag(sender.draggingPasteboard) else {
            return []
        }
        onHoverChanged?(true, normalizedPoint(for: sender))
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        if isInternalDragActive?() == true {
            return []
        }
        guard Self.pasteboardContainsSupportedDrag(sender.draggingPasteboard) else {
            return []
        }
        onHoverChanged?(true, normalizedPoint(for: sender))
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        onHoverChanged?(false, nil)
    }

    override func draggingEnded(_ sender: NSDraggingInfo) {
        onHoverChanged?(false, nil)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        onHoverChanged?(false, nil)
        if isInternalDragActive?() == true {
            return false
        }

        let pb = sender.draggingPasteboard
        var payloads: [DropPayload] = []

        // 1. Local file URLs (highest priority)
        if let urls = pb.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !urls.isEmpty {
            payloads.append(contentsOf: urls.map { .fileURL($0) })
        }

        // 2. File promises (e.g. Safari/Chrome dragged web images, Mail/Photos promises)
        if payloads.isEmpty,
           let receivers = pb.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver],
           !receivers.isEmpty,
           let staging = stagingStorage {
            let destinationDir = staging.sessionDirectory.appendingPathComponent("promises-\(UUID().uuidString)", isDirectory: true)
            try? FileManager.default.createDirectory(at: destinationDir, withIntermediateDirectories: true)

            for receiver in receivers {
                let queue = promiseQueue
                let boxedReceiver = UncheckedSendableBox(value: receiver)
                payloads.append(.asyncTask {
                    await withCheckedContinuation { continuation in
                        boxedReceiver.value.receivePromisedFiles(atDestination: destinationDir, options: [:], operationQueue: queue) { fileURL, error in
                            if let error {
                                continuation.resume(returning: .failure(.stagingFailed(error.localizedDescription)))
                                return
                            }
                            if let data = try? Data(contentsOf: fileURL) {
                                let ext = fileURL.pathExtension.isEmpty ? "png" : fileURL.pathExtension
                                let stem = fileURL.deletingPathExtension().lastPathComponent
                                try? FileManager.default.removeItem(at: fileURL)
                                continuation.resume(
                                    returning: .success(.imageData(data, fileExtension: ext, suggestedName: stem, isFromClipboard: false))
                                )
                            } else {
                                continuation.resume(returning: .success(.fileURL(fileURL)))
                            }
                        }
                    }
                })
            }
        }

        // 3. Raw dragged image data (browser canvas/image drops without file promise)
        if payloads.isEmpty {
            if let png = pb.data(forType: .png) {
                payloads.append(.imageData(png, fileExtension: "png", suggestedName: nil, isFromClipboard: false))
            } else if let jpeg = pb.data(forType: Self.jpegType) {
                payloads.append(.imageData(jpeg, fileExtension: "jpg", suggestedName: nil, isFromClipboard: false))
            } else if let webp = pb.data(forType: Self.webpType) {
                payloads.append(.imageData(webp, fileExtension: "webp", suggestedName: nil, isFromClipboard: false))
            } else if let tiff = pb.data(forType: .tiff),
                      let rep = NSBitmapImageRep(data: tiff),
                      let png = rep.representation(using: .png, properties: [:]) {
                payloads.append(.imageData(png, fileExtension: "png", suggestedName: nil, isFromClipboard: false))
            }
        }

        // 4. Web URL fallback (download image bytes if it's an image URL and option enabled; else .webloc)
        if payloads.isEmpty,
           let urlString = pb.string(forType: .URL),
           let webURL = URL(string: urlString),
           let scheme = webURL.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            let title = pb.string(forType: NSPasteboard.PasteboardType("public.url-name"))
            if shouldDownloadWebImageURLs?() == true && WebImageDownloader.looksLikeImageURL(webURL) {
                payloads.append(.asyncTask {
                    await WebImageDownloader.resolveWebURLOrImage(url: webURL, title: title)
                })
            } else {
                payloads.append(.webURL(webURL, title: title))
            }
        }

        guard !payloads.isEmpty else {
            return false
        }

        onPayloadsDropped?(payloads)
        return true
    }
}
