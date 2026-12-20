import AppKit
import PockitCore

@MainActor
enum ClipboardImporter {
    private static let jpegType = NSPasteboard.PasteboardType("public.jpeg")

    /// Extracts supported clipboard items on explicit user Paste (⌘V / menu click):
    /// 1. File URLs -> local file reference
    /// 2. Images / Screenshots -> staged PNG/JPEG file
    /// 3. Web URL -> staged .webloc
    /// 4. Plain text -> staged .txt
    static func readPayloadsFromGeneralPasteboard() -> [DropPayload] {
        let pb = NSPasteboard.general

        // 1. File URLs
        if let fileURLs = pb.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL], !fileURLs.isEmpty {
            return fileURLs.map { .fileURL($0) }
        }

        // 2. Image data (screenshots via ⌃⇧⌘4, Copy Image in browser/Preview, etc.)
        if let png = pb.data(forType: .png) {
            return [.imageData(png, fileExtension: "png", suggestedName: nil, isFromClipboard: true)]
        }
        if let jpeg = pb.data(forType: jpegType) {
            return [.imageData(jpeg, fileExtension: "jpg", suggestedName: nil, isFromClipboard: true)]
        }
        if let tiff = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]) {
            return [.imageData(png, fileExtension: "png", suggestedName: nil, isFromClipboard: true)]
        }

        // 3. Explicit web URL
        if let urlString = pb.string(forType: .URL),
           let url = URL(string: urlString),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            let title = pb.string(forType: NSPasteboard.PasteboardType("public.url-name"))
            return [.webURL(url, title: title)]
        }

        // 4. Plain text (auto-detect single http/https URL)
        if let text = pb.string(forType: .string) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                if !trimmed.contains("\n"),
                   !trimmed.contains(" "),
                   let url = URL(string: trimmed),
                   let scheme = url.scheme?.lowercased(),
                   scheme == "http" || scheme == "https",
                   url.host() != nil {
                    return [.webURL(url, title: nil)]
                }
                return [.plainText(text)]
            }
        }

        return []
    }

    /// Explicitly copies the validated ShelfItem(s) onto the general pasteboard (⌘C).
    /// For a single staged snippet/image, copies the native text/URL/image representation so ⌘V works everywhere.
    static func copyItemsToPasteboard(_ items: [ShelfItem]) {
        guard !items.isEmpty else { return }
        if items.count == 1, items[0].source.isStagedTemporary {
            copyStagedItemToPasteboard(items[0])
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        let urls = items.map { $0.url as NSURL }
        pb.writeObjects(urls)
    }

    /// One-click copy for staged clipboard/web items (full text, URL, or image data + file URL).
    static func copyStagedItemToPasteboard(_ item: ShelfItem) {
        let pb = NSPasteboard.general
        pb.clearContents()

        switch item.source {
        case .stagedSnippet(let kind, let preview, let originalURL):
            switch kind {
            case .webURL:
                let urlString = originalURL?.absoluteString ?? preview
                let pbItem = NSPasteboardItem()
                pbItem.setString(urlString, forType: .string)
                pbItem.setString(urlString, forType: .URL)
                pb.writeObjects([pbItem])
            case .plainText:
                let fullText = (try? String(contentsOf: item.url, encoding: .utf8)) ?? preview
                pb.setString(fullText, forType: .string)
            }

        case .stagedImage:
            if item.kind != .image {
                pb.writeObjects([item.url as NSURL])
                return
            }
            let pbItem = NSPasteboardItem()
            if let rawData = try? Data(contentsOf: item.url) {
                let ext = item.url.pathExtension.lowercased()
                if ext == "png" {
                    pbItem.setData(rawData, forType: .png)
                } else if ext == "jpg" || ext == "jpeg" {
                    pbItem.setData(rawData, forType: jpegType)
                }
                if let image = NSImage(data: rawData), let tiff = image.tiffRepresentation {
                    pbItem.setData(tiff, forType: .tiff)
                    if ext != "png",
                       let rep = NSBitmapImageRep(data: tiff),
                       let png = rep.representation(using: .png, properties: [:]) {
                        pbItem.setData(png, forType: .png)
                    }
                }
            }
            pbItem.setString(item.url.absoluteString, forType: .fileURL)
            pb.writeObjects([pbItem])

        case .localFile:
            pb.writeObjects([item.url as NSURL])
        }
    }

    static func copyTextToPasteboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
