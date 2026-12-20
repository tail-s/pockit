import Foundation

public enum SnippetKind: String, Sendable, Equatable, Codable {
    case plainText
    case webURL
}

public enum ShelfItemSource: Sendable, Equatable, Hashable {
    case localFile
    case stagedImage
    case stagedSnippet(kind: SnippetKind, previewText: String, originalURL: URL?)

    public var isStagedTemporary: Bool {
        switch self {
        case .localFile:
            return false
        case .stagedImage, .stagedSnippet:
            return true
        }
    }
}

public enum ShelfItemKind: String, Sendable, Equatable, Codable {
    case file
    case folder
    case image
    case text
    case url
}

public enum FileAvailability: String, Sendable, Equatable, Codable {
    case checking
    case ready
    case missing
    case denied
    case offline

    public var isUsable: Bool {
        self == .ready || self == .checking
    }
}

public struct ShelfItem: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let url: URL
    public let dedupKey: String
    public let displayName: String
    public let parentDirectoryName: String
    public let fileSizeBytes: Int64?
    public let kind: ShelfItemKind
    public let source: ShelfItemSource
    public var availability: FileAvailability
    public let addedAt: Date
    public let clipboardChangeCount: Int?

    public init(
        id: UUID = UUID(),
        url: URL,
        dedupKey: String,
        displayName: String,
        parentDirectoryName: String = "",
        fileSizeBytes: Int64? = nil,
        kind: ShelfItemKind,
        source: ShelfItemSource = .localFile,
        availability: FileAvailability = .ready,
        addedAt: Date = Date(),
        clipboardChangeCount: Int? = nil
    ) {
        self.id = id
        self.url = url
        self.dedupKey = dedupKey
        self.displayName = displayName
        self.parentDirectoryName = parentDirectoryName
        self.fileSizeBytes = fileSizeBytes
        self.kind = kind
        self.source = source
        self.availability = availability
        self.addedAt = addedAt
        self.clipboardChangeCount = clipboardChangeCount
    }

    public func withClipboardChangeCount(_ changeCount: Int?) -> ShelfItem {
        ShelfItem(
            id: id,
            url: url,
            dedupKey: dedupKey,
            displayName: displayName,
            parentDirectoryName: parentDirectoryName,
            fileSizeBytes: fileSizeBytes,
            kind: kind,
            source: source,
            availability: availability,
            addedAt: addedAt,
            clipboardChangeCount: changeCount
        )
    }

    public var formattedFileSize: String? {
        guard let bytes = fileSizeBytes, bytes >= 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Staged clipboard/web items (text snippets, web links, screenshots, web images).
    public var isClipboardCategory: Bool {
        source.isStagedTemporary && kind != .file
    }

    /// Local files, local folders, local images, and generated ZIP archives.
    public var isFileCategory: Bool {
        !isClipboardCategory
    }
}

public enum ShelfFilter: String, CaseIterable, Identifiable, Sendable, Equatable {
    case all
    case files
    case clipboard

    public var id: String { rawValue }

    public func matches(_ item: ShelfItem) -> Bool {
        switch self {
        case .all: return true
        case .files: return item.isFileCategory
        case .clipboard: return item.isClipboardCategory
        }
    }
}

public enum DedupKeyBuilder {
    /// Lexically normalizes a file URL path without resolving symlinks or altering case.
    public static func makeLocalFileKey(for url: URL) -> String {
        let rawPath = url.path(percentEncoded: false)
        let normalized = normalizeLexicalPath(rawPath)
        return "file:\(normalized)"
    }

    public static func makeContentHashKey(prefix: String, sha256Hex: String) -> String {
        "\(prefix):\(sha256Hex)"
    }

    public static func normalizeLexicalPath(_ rawPath: String) -> String {
        guard !rawPath.isEmpty else { return "/" }
        let isAbsolute = rawPath.hasPrefix("/")
        var stack: [Substring] = []

        for component in rawPath.split(separator: "/", omittingEmptySubsequences: true) {
            if component == "." {
                continue
            } else if component == ".." {
                if !stack.isEmpty && stack.last != ".." {
                    stack.removeLast()
                } else if !isAbsolute {
                    stack.append("..")
                }
            } else {
                stack.append(component)
            }
        }

        let joined = stack.joined(separator: "/")
        return isAbsolute ? "/\(joined)" : (joined.isEmpty ? "." : joined)
    }
}
