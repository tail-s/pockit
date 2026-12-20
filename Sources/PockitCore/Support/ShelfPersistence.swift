import Foundation

/// Optional local-only shelf persistence for users who enable "Keep items across launches".
/// Only stores local file URLs (never file contents); clears storage file immediately when disabled.
public final class ShelfPersistence: Sendable {
    private struct PersistedEntry: Codable {
        let path: String
    }

    public let fileURL: URL

    public init(directory: URL? = nil) {
        if let directory {
            self.fileURL = directory.appendingPathComponent("saved-shelf.json")
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.fileURL = appSupport
                .appendingPathComponent("Pockit", isDirectory: true)
                .appendingPathComponent("saved-shelf.json")
        }
    }

    public func save(items: [ShelfItem]) {
        let localEntries = items
            .filter { $0.source == .localFile }
            .map { PersistedEntry(path: $0.url.path(percentEncoded: false)) }

        do {
            let dir = fileURL.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: dir.path(percentEncoded: false)) {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            let data = try JSONEncoder().encode(localEntries)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            // Silently ignore write failures; persistence is best-effort.
        }
    }

    public func loadURLs() -> [URL] {
        guard let data = try? Data(contentsOf: fileURL),
              let entries = try? JSONDecoder().decode([PersistedEntry].self, from: data) else {
            return []
        }
        return entries.map { URL(fileURLWithPath: $0.path) }
    }

    public func clearSavedFile() {
        if FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}
