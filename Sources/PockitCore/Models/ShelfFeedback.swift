import Foundation

public enum BuddyReaction: Equatable, Sendable {
    case idle
    case dragHover
    case dropBounce
    case draggingOut
    case exportHappy
    case undoInhale
    case squishyTap
    case duplicateBlink
    case cleared
    case error
}

public enum BuddyPaperStyle: Equatable, Sendable {
    case document
    case image
    case link
    case archive
}

public enum BuddyFullnessTier: Int, Equatable, Sendable {
    case empty = 0
    case light = 1    // 1...3
    case medium = 2   // 4...9
    case full = 3     // 10+

    public init(itemCount: Int) {
        switch itemCount {
        case ...0: self = .empty
        case 1...3: self = .light
        case 4...9: self = .medium
        default: self = .full
        }
    }

    public var visiblePaperCount: Int {
        rawValue
    }

    public var swellScaleX: Double {
        switch self {
        case .empty: return 1.00
        case .light: return 1.04
        case .medium: return 1.09
        case .full: return 1.14
        }
    }

    public var swellScaleY: Double {
        switch self {
        case .empty: return 1.00
        case .light: return 1.02
        case .medium: return 1.05
        case .full: return 1.08
        }
    }
}

public enum ToastKind: Equatable, Sendable {
    case info
    case success
    case warning
    case error
}

public struct ShelfToast: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let message: String
    public let detail: String?
    public let kind: ToastKind
    public let canUndo: Bool

    public init(
        id: UUID = UUID(),
        message: String,
        detail: String? = nil,
        kind: ToastKind = .info,
        canUndo: Bool = false
    ) {
        self.id = id
        self.message = message
        self.detail = detail
        self.kind = kind
        self.canUndo = canUndo
    }
}

public struct UndoEntry: Equatable, Sendable {
    public let originalIndex: Int
    public let item: ShelfItem

    public init(originalIndex: Int, item: ShelfItem) {
        self.originalIndex = originalIndex
        self.item = item
    }
}

public struct UndoRecord: Equatable, Sendable {
    public let id: UUID
    public let entries: [UndoEntry]
    public let expiresAt: Date
    public let wasFullClear: Bool

    public init(
        id: UUID = UUID(),
        entries: [UndoEntry],
        expiresAt: Date,
        wasFullClear: Bool
    ) {
        self.id = id
        self.entries = entries
        self.expiresAt = expiresAt
        self.wasFullClear = wasFullClear
    }

    public var stagedURLs: [URL] {
        entries
            .filter { $0.item.source.isStagedTemporary }
            .map(\.item.url)
    }
}

public struct IngestionSummary: Equatable, Sendable {
    public let addedCount: Int
    public let duplicateCount: Int
    public let overflowCount: Int
    public let failedCount: Int
    public let failureReasons: [String]

    public init(
        addedCount: Int = 0,
        duplicateCount: Int = 0,
        overflowCount: Int = 0,
        failedCount: Int = 0,
        failureReasons: [String] = []
    ) {
        self.addedCount = addedCount
        self.duplicateCount = duplicateCount
        self.overflowCount = overflowCount
        self.failedCount = failedCount
        self.failureReasons = failureReasons
    }
}
