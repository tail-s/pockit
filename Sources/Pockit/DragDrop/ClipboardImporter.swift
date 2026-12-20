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

    /// Explicitly copies the validated ShelfItem file URLs onto the general pasteboard (⌘C).
    static func copyItemsToPasteboard(_ items: [ShelfItem]) {
        guard !items.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        let urls = items.map { $0.url as NSURL }
        pb.writeObjects(urls)
    }

    static func copyTextToPasteboard(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
