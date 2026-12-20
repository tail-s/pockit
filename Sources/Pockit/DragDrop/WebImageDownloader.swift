import Foundation
import PockitCore

/// Attempts to download a dragged `https://` URL as actual image bytes when it points to an image,
/// falling back cleanly to `.webURL` (.webloc) for ordinary webpage links or offline states.
enum WebImageDownloader {
    private static let maxImageBytes = 25 * 1024 * 1024
    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "gif", "heic", "avif", "bmp", "tif", "tiff"
    ]

    static func looksLikeImageURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if imageExtensions.contains(ext) {
            return true
        }
        if let query = url.query?.lowercased() {
            if query.contains("format=jpg") || query.contains("format=jpeg")
                || query.contains("format=png") || query.contains("format=webp") {
                return true
            }
        }
        return false
    }

    static func resolveWebURLOrImage(url: URL, title: String?) async -> Result<DropPayload, IngestionError> {
        guard looksLikeImageURL(url) else {
            return .success(.webURL(url, title: title))
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 4.2
        request.setValue("image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  !data.isEmpty,
                  data.count <= maxImageBytes else {
                return .success(.webURL(url, title: title))
            }

            let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            guard mime.hasPrefix("image/") || looksLikeImageURL(url) else {
                return .success(.webURL(url, title: title))
            }

            let ext = fileExtension(fromMime: mime, url: url)
            let stem = url.deletingPathExtension().lastPathComponent
            let suggested = (!stem.isEmpty && stem != "/") ? stem : title
            return .success(.imageData(data, fileExtension: ext, suggestedName: suggested, isFromClipboard: false))
        } catch {
            // Network unavailable or blocked: fall back to keeping the link as .webloc
            return .success(.webURL(url, title: title))
        }
    }

    private static func fileExtension(fromMime mime: String, url: URL) -> String {
        if mime.contains("png") { return "png" }
        if mime.contains("jpeg") || mime.contains("jpg") { return "jpg" }
        if mime.contains("webp") { return "webp" }
        if mime.contains("gif") { return "gif" }
        if mime.contains("heic") { return "heic" }
        if mime.contains("avif") { return "avif" }
        let ext = url.pathExtension.lowercased()
        return imageExtensions.contains(ext) ? ext : "png"
    }
}
