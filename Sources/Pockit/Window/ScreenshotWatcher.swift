import Darwin
import Foundation

/// Lightweight, zero-polling watcher for newly captured macOS screenshots.
/// Reads macOS's configured `com.apple.screencapture` location (defaulting to ~/Desktop)
/// and verifies files using Apple's `kMDItemIsScreenCapture` xattr or standard screenshot naming.
@MainActor
final class ScreenshotWatcher {
    private var directoryDescriptor: Int32 = -1
    private var dispatchSource: DispatchSourceFileSystemObject?
    private var watchedDirectoryURL: URL?
    private var knownFilenames: Set<String> = []
    private var startedAt: Date = Date()
    private var debounceTask: Task<Void, Never>?

    var onScreenshotDetected: ((URL) -> Void)?

    var isRunning: Bool {
        dispatchSource != nil
    }

    func start() {
        stop()
        let dirURL = Self.resolveScreenshotDirectory()
        let path = dirURL.path(percentEncoded: false)
        let fd = open(path, O_EVTONLY)
        guard fd >= 0 else { return }

        watchedDirectoryURL = dirURL
        directoryDescriptor = fd
        startedAt = Date()
        knownFilenames = Self.currentFilenames(in: dirURL)

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .rename],
            queue: DispatchQueue.global(qos: .utility)
        )

        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleDirectoryScan()
            }
        }

        source.setCancelHandler {
            close(fd)
        }

        dispatchSource = source
        source.resume()
    }

    func stop() {
        debounceTask?.cancel()
        debounceTask = nil
        if let source = dispatchSource {
            source.cancel()
            dispatchSource = nil
        }
        directoryDescriptor = -1
        watchedDirectoryURL = nil
        knownFilenames.removeAll()
    }

    private func scheduleDirectoryScan() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            // macOS writes a hidden temp file first and renames it within ~250ms
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled, let self else { return }
            self.scanForNewScreenshots()
        }
    }

    private func scanForNewScreenshots() {
        guard let dirURL = watchedDirectoryURL else { return }
        let current = Self.currentFilenames(in: dirURL)
        let added = current.subtracting(knownFilenames)
        knownFilenames = current

        let imageExts: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "webp"]
        for name in added.sorted() {
            // Skip hidden temp files created mid-capture
            guard !name.hasPrefix(".") else { continue }
            let url = dirURL.appendingPathComponent(name)
            guard imageExts.contains(url.pathExtension.lowercased()) else { continue }
            guard Self.isLikelyScreenshot(url: url, since: startedAt) else { continue }
            onScreenshotDetected?(url)
        }
    }

    private static func resolveScreenshotDirectory() -> URL {
        if let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
           !custom.isEmpty {
            let expanded = (custom as NSString).expandingTildeInPath
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: expanded, isDirectory: &isDir), isDir.boolValue {
                return URL(fileURLWithPath: expanded, isDirectory: true)
            }
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true)
    }

    private static func currentFilenames(in directory: URL) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? []
        return Set(names)
    }

    private static func isLikelyScreenshot(url: URL, since startDate: Date) -> Bool {
        let path = url.path(percentEncoded: false)

        // Check creation date so moved old files aren't misidentified
        if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
           let created = attrs[.creationDate] as? Date,
           created < startDate.addingTimeInterval(-3.0) {
            return false
        }

        // 1. Official macOS screenshot extended attribute
        if getxattr(path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0 {
            return true
        }

        // 2. Fallback: localized macOS screenshot filename prefixes
        let lower = url.lastPathComponent.lowercased()
        let prefixes = ["screenshot", "screen shot", "스크린샷", "スクリーンショット", "bildschirmfoto", "capture d"]
        return prefixes.contains { lower.hasPrefix($0) }
    }
}
