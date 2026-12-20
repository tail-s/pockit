import AppKit
import Foundation
import PockitCore

/// One-click batch utilities: ZIP compression via macOS `ditto` and native macOS Share Sheet (AirDrop, Mail, Messages).
enum BatchActions {
    /// Compresses the provided items into a single `.zip` inside `StagingStorage` without touching originals.
    static func createZipArchive(
        from items: [ShelfItem],
        in stagingStorage: StagingStorage
    ) async -> Result<ShelfItem, IngestionError> {
        let sourceURLs = items.map(\.url)
        guard !sourceURLs.isEmpty else {
            return .failure(.stagingFailed("No items to compress"))
        }

        return await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyyMMdd-HHmmss"
            let stamp = formatter.string(from: Date())
            let archiveName = "Pockit-\(stamp).zip"

            let workDir = stagingStorage.sessionDirectory
                .appendingPathComponent("zip-work-\(UUID().uuidString)", isDirectory: true)
            let outputDir = stagingStorage.sessionDirectory
                .appendingPathComponent("zip-\(UUID().uuidString)", isDirectory: true)
            let outputZip = outputDir.appendingPathComponent(archiveName)

            defer {
                try? fm.removeItem(at: workDir)
            }

            do {
                try fm.createDirectory(at: workDir, withIntermediateDirectories: true)
                try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)

                // Link or copy entries into a clean flat directory, deduplicating collisions
                var usedNames: Set<String> = []
                for url in sourceURLs {
                    var candidate = url.lastPathComponent
                    if candidate.isEmpty || candidate == "." || candidate == ".." {
                        candidate = "item"
                    }
                    let base = (candidate as NSString).deletingPathExtension
                    let ext = (candidate as NSString).pathExtension
                    var suffix = 2
                    while usedNames.contains(candidate.lowercased()) {
                        candidate = ext.isEmpty ? "\(base)-\(suffix)" : "\(base)-\(suffix).\(ext)"
                        suffix += 1
                    }
                    usedNames.insert(candidate.lowercased())

                    let dest = workDir.appendingPathComponent(candidate)
                    try fm.copyItem(at: url, to: dest)
                }

                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                process.arguments = ["-c", "-k", "--sequesterRsrc", workDir.path(percentEncoded: false), outputZip.path(percentEncoded: false)]
                try process.run()
                process.waitUntilExit()

                guard process.terminationStatus == 0,
                      let attrs = try? fm.attributesOfItem(atPath: outputZip.path(percentEncoded: false)),
                      let size = attrs[.size] as? NSNumber else {
                    try? fm.removeItem(at: outputDir)
                    return .failure(.stagingFailed("ZIP compression failed"))
                }

                let hashInput = Data("\(archiveName)-\(size.int64Value)-\(UUID().uuidString)".utf8)
                let hash = StagingStorage.sha256Hex(of: hashInput)
                let item = ShelfItem(
                    url: outputZip,
                    dedupKey: DedupKeyBuilder.makeContentHashKey(prefix: "zip", sha256Hex: hash),
                    displayName: archiveName,
                    parentDirectoryName: "ZIP",
                    fileSizeBytes: size.int64Value,
                    kind: .file,
                    source: .stagedImage, // Staged temporary artifact cleaned automatically on expiry/quit
                    availability: .ready
                )
                return .success(item)
            } catch {
                try? fm.removeItem(at: outputDir)
                return .failure(.stagingFailed(error.localizedDescription))
            }
        }.value
    }

    @MainActor
    static func presentSharePicker(for items: [ShelfItem], relativeTo view: NSView) {
        let urls = items.map(\.url)
        guard !urls.isEmpty else { return }
        let picker = NSSharingServicePicker(items: urls)
        picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
    }
}
