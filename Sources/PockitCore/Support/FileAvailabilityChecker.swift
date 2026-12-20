import Foundation
import UniformTypeIdentifiers

public protocol FileAvailabilityChecking: Sendable {
    func checkAvailability(for url: URL) -> FileAvailability
    func makeLocalShelfItem(for url: URL) -> Result<ShelfItem, IngestionError>
}

public struct LocalFileAvailabilityChecker: FileAvailabilityChecking {
    public init() {}

    /// Inspects file existence, permissions, and iCloud download state without triggering downloads.
    public func checkAvailability(for url: URL) -> FileAvailability {
        guard url.isFileURL else { return .missing }
        let path = url.path(percentEncoded: false)
        let fm = FileManager.default

        // Check ubiquitous (iCloud) download status first without opening the file.
        if let values = try? url.resourceValues(forKeys: [
            .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey
        ]), values.isUbiquitousItem == true {
            if let status = values.ubiquitousItemDownloadingStatus,
               status == .notDownloaded {
                return .offline
            }
        }

        // Handle symlinks cleanly: lstat/attributes check so broken symlinks report missing,
        // while valid files/folders report ready/denied.
        guard fm.fileExists(atPath: path) else {
            return .missing
        }

        guard fm.isReadableFile(atPath: path) else {
            return .denied
        }

        return .ready
    }

    public func makeLocalShelfItem(for url: URL) -> Result<ShelfItem, IngestionError> {
        guard url.isFileURL else {
            return .failure(.unsupportedType)
        }

        let availability = checkAvailability(for: url)
        if availability == .missing {
            return .failure(.unreadableFile("File not found"))
        }

        let keys: Set<URLResourceKey> = [
            .isDirectoryKey,
            .isPackageKey,
            .fileSizeKey,
            .contentTypeKey,
            .localizedNameKey
        ]
        let values = try? url.resourceValues(forKeys: keys)

        let isDirectory = (values?.isDirectory == true) && (values?.isPackage != true)
        let contentType = values?.contentType
        let kind: ShelfItemKind
        if isDirectory {
            kind = .folder
        } else if let contentType, contentType.conforms(to: .image) {
            kind = .image
        } else {
            kind = .file
        }

        let displayName = url.lastPathComponent.isEmpty
            ? (values?.localizedName ?? url.path(percentEncoded: false))
            : url.lastPathComponent
        let parentDir = url.deletingLastPathComponent().lastPathComponent
        let fileSize: Int64? = isDirectory ? nil : values?.fileSize.map(Int64.init)

        let item = ShelfItem(
            url: url,
            dedupKey: DedupKeyBuilder.makeLocalFileKey(for: url),
            displayName: displayName,
            parentDirectoryName: parentDir,
            fileSizeBytes: fileSize,
            kind: kind,
            source: .localFile,
            availability: availability
        )
        return .success(item)
    }
}
