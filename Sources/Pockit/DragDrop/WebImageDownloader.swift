import Foundation
import PockitCore

/// Securely downloads dragged `https://` image URLs using an ephemeral (zero-cookie, zero-cache)
/// session with strict redirect filtering, streaming 25 MB cap, and image magic-byte validation.
/// Falls back cleanly to `.webURL` (.webloc) for ordinary webpage links or invalid payloads.
enum WebImageDownloader {
    private static let maxImageBytes = 25 * 1024 * 1024
    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "webp", "gif", "heic", "avif", "bmp", "tif", "tiff"
    ]

    private static let redirectDelegate = SafeRedirectDelegate()
    private static let ephemeralSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = 4.2
        config.timeoutIntervalForResource = 5.0
        return URLSession(configuration: config, delegate: redirectDelegate, delegateQueue: nil)
    }()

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

    static func isSafeRemoteHost(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host()?.lowercased(), !host.isEmpty else {
            return false
        }
        // Block loopback and link-local metadata endpoints to prevent SSRF via crafted URLs/redirects
        if host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "0.0.0.0"
            || host.hasSuffix(".local") || host.hasPrefix("169.254.") || host.hasPrefix("127.") {
            return false
        }
        return true
    }

    static func hasValidImageMagicBytes(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }
        let b = [UInt8](data.prefix(12))

        // PNG: 89 50 4E 47 0D 0A 1A 0A
        if b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 { return true }
        // JPEG: FF D8 FF
        if b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF { return true }
        // GIF: GIF87a / GIF89a
        if b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x38 { return true }
        // WebP: RIFF....WEBP
        if b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46
            && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50 { return true }
        // TIFF: II*\0 or MM\0*
        if (b[0] == 0x49 && b[1] == 0x49 && b[2] == 0x2A && b[3] == 0x00)
            || (b[0] == 0x4D && b[1] == 0x4D && b[2] == 0x00 && b[3] == 0x2A) { return true }
        // BMP: BM
        if b[0] == 0x42 && b[1] == 0x4D { return true }
        // HEIC / AVIF ISO BMFF container: ....ftyp
        if b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70 { return true }

        return false
    }

    static func resolveWebURLOrImage(url: URL, title: String?) async -> Result<DropPayload, IngestionError> {
        guard looksLikeImageURL(url), isSafeRemoteHost(url) else {
            return .success(.webURL(url, title: title))
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 4.2
        request.setValue("image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")

        do {
            let (byteStream, response) = try await ephemeralSession.bytes(for: request)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                return .success(.webURL(url, title: title))
            }

            if http.expectedContentLength > Int64(maxImageBytes) {
                return .success(.webURL(url, title: title))
            }

            let mime = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if !mime.isEmpty && !mime.hasPrefix("image/") && !mime.contains("octet-stream") {
                return .success(.webURL(url, title: title))
            }

            var data = Data()
            if http.expectedContentLength > 0 {
                data.reserveCapacity(min(Int(http.expectedContentLength), 2 * 1024 * 1024))
            }
            for try await byte in byteStream {
                data.append(byte)
                if data.count > maxImageBytes {
                    return .success(.webURL(url, title: title))
                }
            }

            guard !data.isEmpty, hasValidImageMagicBytes(data) else {
                return .success(.webURL(url, title: title))
            }

            let ext = fileExtension(fromMime: mime, url: url)
            let stem = url.deletingPathExtension().lastPathComponent
            let suggested = (!stem.isEmpty && stem != "/") ? stem : title
            return .success(.imageData(data, fileExtension: ext, suggestedName: suggested, isFromClipboard: false))
        } catch {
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

private final class SafeRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        if let targetURL = request.url, WebImageDownloader.isSafeRemoteHost(targetURL) {
            completionHandler(request)
        } else {
            completionHandler(nil)
        }
    }
}
