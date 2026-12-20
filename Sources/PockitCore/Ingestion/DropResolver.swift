import Foundation

public enum DropPayload: Sendable {
    case fileURL(URL)
    case imageData(Data, fileExtension: String, suggestedName: String?, isFromClipboard: Bool)
    case webURL(URL, title: String?)
    case plainText(String)
    case asyncTask(@Sendable () async -> Result<DropPayload, IngestionError>)
}

public final class DropResolver: Sendable {
    public let timeoutSeconds: TimeInterval
    private let availabilityChecker: FileAvailabilityChecking
    private let stagingStorage: StagingStorage

    public init(
        timeoutSeconds: TimeInterval = 5.0,
        availabilityChecker: FileAvailabilityChecking = LocalFileAvailabilityChecker(),
        stagingStorage: StagingStorage
    ) {
        self.timeoutSeconds = timeoutSeconds
        self.availabilityChecker = availabilityChecker
        self.stagingStorage = stagingStorage
    }

    /// Resolves a batch of payloads off the main thread with a per-item timeout,
    /// returning results tagged with their original input index so caller order is strictly preserved.
    public func resolve(payloads: [DropPayload]) async -> [PendingIngestionItem] {
        guard !payloads.isEmpty else { return [] }

        return await withTaskGroup(of: PendingIngestionItem.self) { group in
            for (index, payload) in payloads.enumerated() {
                group.addTask { [timeoutSeconds, availabilityChecker, stagingStorage] in
                    let result = await Self.resolveSingle(
                        payload: payload,
                        timeoutSeconds: timeoutSeconds,
                        availabilityChecker: availabilityChecker,
                        stagingStorage: stagingStorage
                    )
                    return PendingIngestionItem(originalIndex: index, result: result)
                }
            }

            var results: [PendingIngestionItem] = []
            results.reserveCapacity(payloads.count)
            for await item in group {
                results.append(item)
            }
            return results.sorted { $0.originalIndex < $1.originalIndex }
        }
    }

    private static func resolveSingle(
        payload: DropPayload,
        timeoutSeconds: TimeInterval,
        availabilityChecker: FileAvailabilityChecking,
        stagingStorage: StagingStorage
    ) async -> Result<ShelfItem, IngestionError> {
        switch payload {
        case .fileURL(let url):
            return availabilityChecker.makeLocalShelfItem(for: url)
        case .imageData(let data, let ext, let suggestedName, let isFromClipboard):
            return stagingStorage.stageImage(
                data: data,
                fileExtension: ext,
                suggestedName: suggestedName,
                isFromClipboard: isFromClipboard
            )
        case .webURL(let url, let title):
            return stagingStorage.stageWebURL(url, title: title)
        case .plainText(let text):
            return stagingStorage.stageText(text)
        case .asyncTask(let work):
            let resolvedPayload: Result<DropPayload, IngestionError> = await withTaskGroup(
                of: Result<DropPayload, IngestionError>.self
            ) { group in
                group.addTask {
                    await work()
                }
                group.addTask {
                    let nanos = UInt64(max(0.05, timeoutSeconds) * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: nanos)
                    return .failure(.timedOut)
                }

                let first = await group.next() ?? .failure(.timedOut)
                group.cancelAll()
                return first
            }

            switch resolvedPayload {
            case .failure(let err):
                return .failure(err)
            case .success(let inner):
                return await resolveSingle(
                    payload: inner,
                    timeoutSeconds: timeoutSeconds,
                    availabilityChecker: availabilityChecker,
                    stagingStorage: stagingStorage
                )
            }
        }
    }
}
