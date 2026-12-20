import CryptoKit
import Foundation

public final class StagingStorage: StagedFileCleaning, @unchecked Sendable {
    public let sessionDirectory: URL
    private let fileManager: FileManager
    private let lock = NSLock()
    private var counter: Int = 0

    public init(
        baseDirectory: URL = FileManager.default.temporaryDirectory.appendingPathComponent("PockitStaging", isDirectory: true),
        sessionID: String = UUID().uuidString,
        fileManager: FileManager = .default
    ) {
        self.fileManager = fileManager
        self.sessionDirectory = baseDirectory.appendingPathComponent(sessionID, isDirectory: true)
    }

    private func ensureSessionDirectory() throws {
        if !fileManager.fileExists(atPath: sessionDirectory.path(percentEncoded: false)) {
            try fileManager.createDirectory(at: sessionDirectory, withIntermediateDirectories: true)
        }
    }

    private func nextSequence() -> Int {
        lock.lock()
        defer { lock.unlock() }
        counter += 1
        return counter
    }

    public static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Saves raw image bytes into the session staging folder as a real file so any app can receive it via drag-out.
    public func stageImage(
        data: Data,
        fileExtension: String = "png",
        suggestedName: String? = nil,
        isFromClipboard: Bool = false
    ) -> Result<ShelfItem, IngestionError> {
        guard !data.isEmpty else {
            return .failure(.stagingFailed("Empty image data"))
        }

        do {
            try ensureSessionDirectory()
            let hash = Self.sha256Hex(of: data)
            let seq = nextSequence()
            let ext = sanitizeExtension(fileExtension, fallback: "png")
            let baseName: String
            if let suggested = suggestedName, !suggested.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                baseName = sanitizeFilename(suggested)
            } else {
                let prefix = isFromClipboard ? "Clipboard-Image" : "Web-Image"
                baseName = "\(prefix)-\(seq)"
            }
            let fileName = baseName.lowercased().hasSuffix(".\(ext)") ? baseName : "\(baseName).\(ext)"
            let uniqueFolder = sessionDirectory.appendingPathComponent("\(seq)-\(hash.prefix(8))", isDirectory: true)
            try fileManager.createDirectory(at: uniqueFolder, withIntermediateDirectories: true)
            let fileURL = uniqueFolder.appendingPathComponent(fileName)
            try data.write(to: fileURL, options: .atomic)

            let item = ShelfItem(
                url: fileURL,
                dedupKey: DedupKeyBuilder.makeContentHashKey(prefix: "image", sha256Hex: hash),
                displayName: fileName,
                parentDirectoryName: isFromClipboard ? "Clipboard" : "Web",
                fileSizeBytes: Int64(data.count),
                kind: .image,
                source: .stagedImage,
                availability: .ready
            )
            return .success(item)
        } catch {
            return .failure(.stagingFailed("Could not stage image"))
        }
    }

    /// Stages plain text as a `.txt` file with preview metadata.
    public func stageText(_ rawText: String) -> Result<ShelfItem, IngestionError> {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = rawText.data(using: .utf8) else {
            return .failure(.stagingFailed("Empty text"))
        }

        do {
            try ensureSessionDirectory()
            let hash = Self.sha256Hex(of: data)
            let seq = nextSequence()
            let preview = String(trimmed.replacingOccurrences(of: "\n", with: " ").prefix(80))
            let titleStem = sanitizeFilename(String(preview.prefix(32)), fallback: "Note-\(seq)")
            let fileName = "\(titleStem).txt"
            let uniqueFolder = sessionDirectory.appendingPathComponent("\(seq)-\(hash.prefix(8))", isDirectory: true)
            try fileManager.createDirectory(at: uniqueFolder, withIntermediateDirectories: true)
            let fileURL = uniqueFolder.appendingPathComponent(fileName)
            try data.write(to: fileURL, options: .atomic)

            let item = ShelfItem(
                url: fileURL,
                dedupKey: DedupKeyBuilder.makeContentHashKey(prefix: "text", sha256Hex: hash),
                displayName: fileName,
                parentDirectoryName: "Clipboard",
                fileSizeBytes: Int64(data.count),
                kind: .text,
                source: .stagedSnippet(kind: .plainText, previewText: preview, originalURL: nil),
                availability: .ready
            )
            return .success(item)
        } catch {
            return .failure(.stagingFailed("Could not stage text"))
        }
    }

    /// Stages a web URL as a macOS `.webloc` file so it can be dragged into Finder, browsers, or chat apps.
    public func stageWebURL(_ url: URL, title: String? = nil) -> Result<ShelfItem, IngestionError> {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return .failure(.unsupportedType)
        }

        do {
            try ensureSessionDirectory()
            let canonical = url.absoluteString
            let hash = Self.sha256Hex(of: Data(canonical.utf8))
            let seq = nextSequence()
            let host = url.host() ?? "Link"
            let stem = sanitizeFilename(title ?? host, fallback: "Link-\(seq)")
            let fileName = "\(stem).webloc"
            let plist: [String: Any] = ["URL": canonical]
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)

            let uniqueFolder = sessionDirectory.appendingPathComponent("\(seq)-\(hash.prefix(8))", isDirectory: true)
            try fileManager.createDirectory(at: uniqueFolder, withIntermediateDirectories: true)
            let fileURL = uniqueFolder.appendingPathComponent(fileName)
            try data.write(to: fileURL, options: .atomic)

            let item = ShelfItem(
                url: fileURL,
                dedupKey: DedupKeyBuilder.makeContentHashKey(prefix: "url", sha256Hex: hash),
                displayName: fileName,
                parentDirectoryName: host,
                fileSizeBytes: Int64(data.count),
                kind: .url,
                source: .stagedSnippet(kind: .webURL, previewText: canonical, originalURL: url),
                availability: .ready
            )
            return .success(item)
        } catch {
            return .failure(.stagingFailed("Could not stage link"))
        }
    }

    public func removeStagedFiles(at urls: [URL]) {
        let sessionPath = sessionDirectory.standardizedFileURL.path(percentEncoded: false)
        let sessionPrefix = sessionPath.hasSuffix("/") ? sessionPath : "\(sessionPath)/"
        for url in urls {
            let parent = url.deletingLastPathComponent()
            let targetPath = url.standardizedFileURL.path(percentEncoded: false)
            // Safety guard: NEVER touch anything outside our dedicated session temp directory.
            guard targetPath.hasPrefix(sessionPrefix) else { continue }
            try? fileManager.removeItem(at: url)
            let parentPath = parent.standardizedFileURL.path(percentEncoded: false)
            if parentPath.hasPrefix(sessionPrefix) && parentPath != sessionPath {
                try? fileManager.removeItem(at: parent)
            }
        }
    }

    public func cleanupSessionDirectory() {
        let path = sessionDirectory.path(percentEncoded: false)
        if fileManager.fileExists(atPath: path) {
            try? fileManager.removeItem(at: sessionDirectory)
        }
    }

    private func sanitizeExtension(_ raw: String, fallback: String) -> String {
        let cleaned = raw
            .lowercased()
            .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        return cleaned.isEmpty ? fallback : cleaned
    }

    private func sanitizeFilename(_ raw: String, fallback: String = "Item") -> String {
        let forbidden = CharacterSet(charactersIn: "/:\\?%*|\"<>")
            .union(.controlCharacters)
            .union(.newlines)
        let components = raw.components(separatedBy: forbidden)
        let joined = components
            .joined(separator: " ")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let limited = String(joined.prefix(48)).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        return limited.isEmpty ? fallback : limited
    }
}
