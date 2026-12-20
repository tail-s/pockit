import AppKit
import QuickLookThumbnailing
import SwiftUI

/// Asynchronously generates and caches crisp file/image/PDF thumbnails via QuickLookThumbnailing,
/// falling back immediately to the native macOS workspace icon so list scrolling stays 60/120fps.
@MainActor
final class ThumbnailCache: ObservableObject {
    static let shared = ThumbnailCache()

    private let cache = NSCache<NSString, NSImage>()
    private var inFlightKeys: Set<String> = []
    @Published private(set) var revision: Int = 0

    init() {
        cache.countLimit = 180
    }

    func thumbnail(for url: URL, size: CGSize = CGSize(width: 72, height: 72)) -> NSImage {
        let key = "\(url.path(percentEncoded: false))-\(Int(size.width))x\(Int(size.height))"
        if let cached = cache.object(forKey: key as NSString) {
            return cached
        }

        let fallback = NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))
        fallback.size = NSSize(width: 36, height: 36)

        if !inFlightKeys.contains(key) {
            inFlightKeys.insert(key)
            let scale = NSScreen.main?.backingScaleFactor ?? 2.0
            let request = QLThumbnailGenerator.Request(
                fileAt: url,
                size: size,
                scale: scale,
                representationTypes: .thumbnail
            )

            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] rep, _ in
                let cgImage = rep?.cgImage
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.inFlightKeys.remove(key)
                    if let cgImage {
                        let image = NSImage(cgImage: cgImage, size: NSSize(width: size.width / 2, height: size.height / 2))
                        self.cache.setObject(image, forKey: key as NSString)
                        self.revision &+= 1
                    } else {
                        self.cache.setObject(fallback, forKey: key as NSString)
                    }
                }
            }
        }

        return fallback
    }

    func clear() {
        cache.removeAllObjects()
    }
}

struct FileThumbnailView: View {
    let url: URL
    let availability: Bool
    @ObservedObject private var cache = ThumbnailCache.shared

    var body: some View {
        let _ = cache.revision
        let image = cache.thumbnail(for: url)
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: 34, height: 34)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .opacity(availability ? 1.0 : 0.45)
    }
}
