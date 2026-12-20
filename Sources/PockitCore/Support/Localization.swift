import Foundation

public enum ResolvedLanguage: String, Sendable, Equatable {
    case korean
    case english
    case japanese
}

public struct PockitStrings: Sendable {
    public let resolved: ResolvedLanguage

    public init(language: AppLanguage, preferredLanguages: [String] = Locale.preferredLanguages) {
        switch language {
        case .korean:
            self.resolved = .korean
        case .english:
            self.resolved = .english
        case .japanese:
            self.resolved = .japanese
        case .system:
            let primary = preferredLanguages.first?.lowercased() ?? "en"
            if primary.hasPrefix("ko") {
                self.resolved = .korean
            } else if primary.hasPrefix("ja") {
                self.resolved = .japanese
            } else {
                self.resolved = .english
            }
        }
    }

    private func pick(ko: String, en: String, ja: String) -> String {
        switch resolved {
        case .korean: return ko
        case .english: return en
        case .japanese: return ja
        }
    }

    // MARK: - General & Empty State
    public var appName: String { "Pockit" }

    public var emptyTitle: String {
        pick(
            ko: "파일을 잠시 맡겨두세요",
            en: "Keep files here for a moment",
            ja: "ファイルをここに一時保管"
        )
    }

    public var emptySubtitle: String {
        pick(
            ko: "파일·이미지를 끌거나 ⌘V로 붙여넣으세요",
            en: "Drop files or images, or press ⌘V",
            ja: "ファイル・画像をドロップ、または ⌘V で貼り付け"
        )
    }

    public var filterAll: String {
        pick(ko: "전체", en: "All", ja: "すべて")
    }

    public var filterFiles: String {
        pick(ko: "파일", en: "Files", ja: "ファイル")
    }

    public var filterClipboard: String {
        pick(ko: "클립보드", en: "Clipboard", ja: "クリップボード")
    }

    public var emptyFilesFilterTitle: String {
        pick(ko: "담긴 파일이 없어요", en: "No files in pocket", ja: "ファイルがありません")
    }

    public var emptyClipboardFilterTitle: String {
        pick(ko: "담긴 클립보드 항목이 없어요", en: "No clipboard items yet", ja: "クリップボード項目がありません")
    }

    public func filterLabel(_ filter: ShelfFilter) -> String {
        switch filter {
        case .all: return filterAll
        case .files: return filterFiles
        case .clipboard: return filterClipboard
        }
    }

    public func clearFilteredTooltip(_ filter: ShelfFilter) -> String {
        switch filter {
        case .all:
            return clearShelfMenu
        case .files:
            return pick(ko: "파일 목록만 비우기", en: "Clear files only", ja: "ファイルのみ空にする")
        case .clipboard:
            return pick(ko: "클립보드 목록만 비우기", en: "Clear clipboard items only", ja: "クリップボード項目のみ空にする")
        }
    }

    public var dropHerePrompt: String {
        pick(ko: "여기에 놓으세요", en: "Drop items here", ja: "ここにドロップ")
    }

    public var sessionHint: String {
        pick(
            ko: "앱을 종료하면 목록이 비워져요",
            en: "Items clear when you quit Pockit",
            ja: "アプリを終了するとリストは空になります"
        )
    }

    public var persistedSessionHint: String {
        pick(
            ko: "앱을 다시 열어도 로컬 파일 목록이 유지돼요",
            en: "Local files stay saved across launches",
            ja: "再起動してもローカルファイルのリストを保持します"
        )
    }

    // MARK: - Actions & Buttons
    public var openDrawer: String {
        pick(ko: "서랍 열기", en: "Open Shelf", ja: "ポケットを開く")
    }

    public var hideDrawer: String {
        pick(ko: "서랍 숨기기", en: "Hide Shelf", ja: "ポケットを隠す")
    }

    public var pasteFromClipboard: String {
        pick(ko: "클립보드에서 담기", en: "Paste from Clipboard", ja: "クリップボードから追加")
    }

    public var copyAllFiles: String {
        pick(ko: "전체 파일 복사", en: "Copy All Files", ja: "すべてコピー")
    }

    public var copySelectedFiles: String {
        pick(ko: "선택 파일 복사", en: "Copy Selected Files", ja: "選択項目をコピー")
    }

    public var copySingleItem: String {
        pick(ko: "파일 복사", en: "Copy File", ja: "ファイルをコピー")
    }

    public var clearShelf: String {
        pick(ko: "비우기", en: "Clear", ja: "空にする")
    }

    public var clearShelfMenu: String {
        pick(ko: "목록 비우기", en: "Clear Shelf", ja: "リストを空にする")
    }

    public var settings: String {
        pick(ko: "설정…", en: "Settings…", ja: "設定…")
    }

    public var quitApp: String {
        pick(ko: "Pockit 종료", en: "Quit Pockit", ja: "Pockitを終了")
    }

    public var undo: String {
        pick(ko: "실행 취소", en: "Undo", ja: "取り消す")
    }

    public var revealInFinder: String {
        pick(ko: "Finder에서 보기", en: "Reveal in Finder", ja: "Finderで表示")
    }

    public var removeFromShelf: String {
        pick(ko: "목록에서 빼기", en: "Remove from Shelf", ja: "リストから外す")
    }

    public var copyTextValue: String {
        pick(ko: "내용 복사", en: "Copy Content", ja: "内容をコピー")
    }

    public var recheckItem: String {
        pick(ko: "다시 확인", en: "Recheck", ja: "再確認")
    }

    public var quickLook: String {
        pick(ko: "미리보기", en: "Quick Look", ja: "クイックルック")
    }

    public var shareItems: String {
        pick(ko: "공유 (AirDrop 등)", en: "Share (AirDrop…)", ja: "共有（AirDropなど）")
    }

    public var compressToZip: String {
        pick(ko: "ZIP으로 묶기", en: "Compress to ZIP", ja: "ZIPにまとめる")
    }

    public var zipCreatedToast: String {
        pick(ko: "ZIP 파일을 만들었어요", en: "Created ZIP archive", ja: "ZIPアーカイブを作成しました")
    }

    public var zipFailedToast: String {
        pick(ko: "ZIP 압축에 실패했어요", en: "Could not create ZIP archive", ja: "ZIP圧縮に失敗しました")
    }

    public var screenshotCollectedToast: String {
        pick(ko: "새 스크린샷을 주머니에 담았어요", en: "Added new screenshot to pocket", ja: "新しいスクリーンショットを追加しました")
    }

    public func dragAllLabel(count: Int) -> String {
        pick(
            ko: "모두 끌기 (\(count))",
            en: "Drag all (\(count))",
            ja: "すべてドラッグ (\(count))"
        )
    }

    public func dragSelectedLabel(count: Int) -> String {
        pick(
            ko: "선택 끌기 (\(count))",
            en: "Drag selected (\(count))",
            ja: "選択をドラッグ (\(count))"
        )
    }

    public func menuBarAccessibilityLabel(count: Int) -> String {
        if count == 0 {
            return pick(ko: "Pockit, 비어 있음", en: "Pockit, empty", ja: "Pockit、空です")
        }
        return pick(
            ko: "Pockit, 항목 \(count)개",
            en: "Pockit, \(count) \(count == 1 ? "item" : "items")",
            ja: "Pockit、\(count)件の項目"
        )
    }

    // MARK: - Item Badges & Availability
    public var badgeWebImage: String {
        pick(ko: "웹 이미지", en: "Web Image", ja: "Web画像")
    }

    public var badgeClipboardImage: String {
        pick(ko: "클립보드 이미지", en: "Clipboard Image", ja: "クリップボード画像")
    }

    public var badgeTextSnippet: String {
        pick(ko: "텍스트", en: "Text", ja: "テキスト")
    }

    public var badgeWebLink: String {
        pick(ko: "웹 링크", en: "Web Link", ja: "Webリンク")
    }

    public var badgeFolder: String {
        pick(ko: "폴더", en: "Folder", ja: "フォルダ")
    }

    public var statusNeedsAttention: String {
        pick(ko: "확인 필요", en: "Needs attention", ja: "要確認")
    }

    public var statusMissing: String {
        pick(ko: "원본 파일을 찾을 수 없음", en: "Original file not found", ja: "元のファイルが見つかりません")
    }

    public var statusDenied: String {
        pick(ko: "접근 권한 없음", en: "Permission denied", ja: "アクセス権がありません")
    }

    public var statusOffline: String {
        pick(ko: "클라우드에서 다운로드 필요", en: "Download in Finder first", ja: "Finderでダウンロードが必要")
    }

    // MARK: - Feedback & Toasts
    public var dragHandleClickHint: String {
        pick(
            ko: "다른 앱으로 끌어 놓으세요",
            en: "Drag to another app to drop",
            ja: "他のアプリへドラッグしてドロップしてください"
        )
    }

    public var allDuplicatesToast: String {
        pick(ko: "이미 담긴 항목이에요", en: "Already in your pocket", ja: "すでにポケットに入っています")
    }

    public var clipboardEmptyToast: String {
        pick(ko: "클립보드에 담을 항목이 없어요", en: "Nothing to paste from clipboard", ja: "クリップボードに追加できる項目がありません")
    }

    public var clipboardDismissedToast: String {
        pick(ko: "이미 삭제한 클립보드 항목이에요", en: "Already removed from pocket", ja: "削除済みのクリップボード項目です")
    }

    public var clipboardDismissedDetail: String {
        pick(ko: "새로 복사하면 다시 담을 수 있어요", en: "Copy something new to paste again", ja: "新しくコピーすると再度追加できます")
    }

    public var capacityReachedToast: String {
        pick(ko: "최대 100개까지 담을 수 있어요", en: "You can keep up to 100 items", ja: "最大100件まで保管できます")
    }

    public var shelfClearedToast: String {
        pick(ko: "목록을 비웠어요", en: "Shelf cleared", ja: "リストを空にしました")
    }

    public var itemRemovedToast: String {
        pick(ko: "목록에서 뺐어요", en: "Removed from shelf", ja: "リストから外しました")
    }

    public var copiedToClipboardToast: String {
        pick(ko: "클립보드에 복사했어요", en: "Copied to clipboard", ja: "クリップボードにコピーしました")
    }

    public var accessFailureDetail: String {
        pick(
            ko: "Finder에서 파일을 확인한 뒤 다시 시도하세요",
            en: "Check the file in Finder and try again",
            ja: "Finderでファイルを確認してから再試行してください"
        )
    }

    public func unavailableItemsBlocked(count: Int) -> String {
        pick(
            ko: "사용할 수 없는 파일 \(count)개를 확인하세요",
            en: "Check \(count) unavailable \(count == 1 ? "item" : "items") first",
            ja: "利用できないファイル\(count)件を確認してください"
        )
    }

    public func restoredToast(restored: Int, skipped: Int) -> String {
        if skipped > 0 {
            return pick(
                ko: "\(restored)개 복구 · 제외 \(skipped)개",
                en: "Restored \(restored) · \(skipped) skipped",
                ja: "\(restored)件を復元 · \(skipped)件をスキップ"
            )
        }
        return pick(
            ko: "\(restored)개 복구했어요",
            en: "Restored \(restored) \(restored == 1 ? "item" : "items")",
            ja: "\(restored)件を復元しました"
        )
    }

    public func ingestionSummaryToast(_ summary: IngestionSummary) -> String {
        if summary.addedCount == 0 && summary.duplicateCount > 0 && summary.failedCount == 0 && summary.overflowCount == 0 {
            return allDuplicatesToast
        }
        if summary.addedCount == 0 && summary.overflowCount > 0 && summary.failedCount == 0 {
            return capacityReachedToast
        }
        var parts: [String] = []
        if summary.addedCount > 0 {
            parts.append(pick(ko: "\(summary.addedCount)개 담음", en: "Added \(summary.addedCount)", ja: "\(summary.addedCount)件追加"))
        }
        if summary.duplicateCount > 0 {
            parts.append(pick(ko: "중복 \(summary.duplicateCount)개", en: "\(summary.duplicateCount) duplicate", ja: "重複 \(summary.duplicateCount)件"))
        }
        if summary.overflowCount > 0 {
            parts.append(pick(ko: "초과 \(summary.overflowCount)개", en: "\(summary.overflowCount) over limit", ja: "上限超過 \(summary.overflowCount)件"))
        }
        if summary.failedCount > 0 {
            parts.append(pick(ko: "실패 \(summary.failedCount)개", en: "\(summary.failedCount) failed", ja: "失敗 \(summary.failedCount)件"))
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Settings
    public var settingsTitle: String {
        pick(ko: "Pockit 설정", en: "Pockit Settings", ja: "Pockit 設定")
    }

    public var sectionGeneral: String {
        pick(ko: "일반", en: "General", ja: "一般")
    }

    public var sectionTriggers: String {
        pick(ko: "자동 열기 트리거", en: "Triggers", ja: "呼び出しトリガー")
    }

    public var sectionBuddy: String {
        pick(ko: "캐릭터 및 표시", en: "Pocket Buddy & Display", ja: "キャラクターと表示")
    }

    public var drawerPosition: String {
        pick(ko: "서랍 위치", en: "Drawer Position", ja: "ポケットの位置")
    }

    public var edgeRight: String {
        pick(ko: "오른쪽", en: "Right", ja: "右側")
    }

    public var edgeLeft: String {
        pick(ko: "왼쪽", en: "Left", ja: "左側")
    }

    public var launchAtLogin: String {
        pick(ko: "로그인 시 자동 실행", en: "Launch at Login", ja: "ログイン時に自動起動")
    }

    public var postDragAction: String {
        pick(ko: "꺼낸 뒤 동작", en: "After Dragging Out", ja: "取り出し後の動作")
    }

    public var postDragKeep: String {
        pick(ko: "목록 유지", en: "Keep items", ja: "リストを維持")
    }

    public var postDragHide: String {
        pick(ko: "서랍 자동 숨기기", en: "Hide shelf automatically", ja: "自動で隠す")
    }

    public var postDragClear: String {
        pick(ko: "목록 자동 비우기", en: "Clear shelf automatically", ja: "自動で空にする")
    }

    public var edgeAutoOpen: String {
        pick(ko: "화면 가장자리 자동 열기", en: "Open at screen edge when dragging", ja: "画面端へのドラッグで自動で開く")
    }

    public var edgeDelayLabel: String {
        pick(ko: "열림 지연 시간", en: "Hover delay", ja: "開くまでの待機時間")
    }

    public var shakeToSummon: String {
        pick(ko: "드래그 중 흔들기(Shake)로 열기", en: "Shake cursor while dragging to open", ja: "ドラッグ中にカーソルを振って開く")
    }

    public var shakeSensitivity: String {
        pick(ko: "흔들기 민감도", en: "Shake sensitivity", ja: "シェイク感度")
    }

    public var sensitivityLow: String {
        pick(ko: "낮음", en: "Low", ja: "低")
    }

    public var sensitivityMedium: String {
        pick(ko: "보통", en: "Medium", ja: "標準")
    }

    public var sensitivityHigh: String {
        pick(ko: "높음", en: "High", ja: "高")
    }

    public var globalHotKey: String {
        pick(ko: "전역 단축키", en: "Global Shortcut", ja: "グローバルショートカット")
    }

    public var hotKeyRecording: String {
        pick(ko: "단축키를 누르세요…", en: "Press shortcut…", ja: "キーを入力…")
    }

    public var hotKeyNone: String {
        pick(ko: "설정 안 함", en: "None", ja: "未設定")
    }

    public var hotKeyClear: String {
        pick(ko: "해제", en: "Clear", ja: "解除")
    }

    public var hotKeyReset: String {
        pick(ko: "기본값", en: "Reset", ja: "初期値")
    }

    public var hotKeyConflictNotice: String {
        pick(
            ko: "다른 앱과 단축키가 충돌해 등록할 수 없어요. 다른 조합으로 변경해 주세요.",
            en: "Shortcut conflicts with another app. Choose a different combination.",
            ja: "他のアプリのショートカットと競合しています。別の組み合わせを設定してください。"
        )
    }

    public var buddyMotion: String {
        pick(ko: "Pocket Buddy 움직임", en: "Pocket Buddy animations", ja: "Pocket Buddyのアニメーション")
    }

    public var idleBlink: String {
        pick(ko: "비어 있을 때 눈 깜빡이기", en: "Blink eyes while empty", ja: "空のときにまばたきする")
    }

    public var reduceMotionNote: String {
        pick(
            ko: "시스템의 '동작 줄이기' 설정이 켜져 있으면 애니메이션이 자동으로 줄어듭니다.",
            en: "macOS Reduce Motion automatically takes priority over animations.",
            ja: "macOSの「視差効果を減らす」がオンの場合、自動的に優先されます。"
        )
    }

    public var displayLanguage: String {
        pick(ko: "표시 언어", en: "Language", ja: "表示言語")
    }

    public var languageSystem: String {
        pick(ko: "시스템 기본값", en: "System Default", ja: "システム設定に従う")
    }

    public var showMenuBarCount: String {
        pick(ko: "메뉴 막대에 항목 수 표시", en: "Show item count in menu bar", ja: "メニューバーに項目数を表示")
    }

    public var persistShelfToggle: String {
        pick(ko: "앱을 종료해도 로컬 파일 목록 유지", en: "Keep local files across launches", ja: "アプリ終了後もローカル項目を保持")
    }

    public var autoCollectScreenshots: String {
        pick(ko: "스크린샷 찍을 때 자동으로 담기", en: "Auto-collect new screenshots", ja: "スクリーンショットを自動で追加")
    }

    public var downloadWebImageURLs: String {
        pick(ko: "웹 이미지 링크 드롭 시 실제 이미지로 저장", en: "Download dragged web image links as image files", ja: "Web画像リンクのドロップ時に実画像として保存")
    }

    public var shakeTestPrompt: String {
        pick(ko: "여기서 커서를 빠르게 흔들어 민감도를 테스트해 보세요", en: "Wiggle your cursor here to test sensitivity", ja: "ここでカーソルを素早く振って感度をテスト")
    }

    public var shakeTestDetected: String {
        pick(ko: "흔들기 감지됨!", en: "Shake detected!", ja: "シェイクを検出しました！")
    }

    public var sectionProductivity: String {
        pick(ko: "생산성 및 편의 기능", en: "Productivity", ja: "便利機能")
    }

    // MARK: - Updates (Sparkle 2)
    public var sectionUpdates: String {
        pick(ko: "소프트웨어 업데이트", en: "Software Updates", ja: "ソフトウェアアップデート")
    }

    public var checkForUpdatesMenu: String {
        pick(ko: "업데이트 확인…", en: "Check for Updates…", ja: "アップデートを確認…")
    }

    public var checkNowButton: String {
        pick(ko: "지금 확인", en: "Check Now", ja: "今すぐ確認")
    }

    public var autoCheckUpdates: String {
        pick(ko: "자동으로 업데이트 확인", en: "Check for updates automatically", ja: "アップデートを自動的に確認")
    }

    public var autoDownloadUpdates: String {
        pick(ko: "업데이트 자동 다운로드", en: "Automatically download updates", ja: "アップデートを自動ダウンロード")
    }

    public var currentVersionLabel: String {
        pick(ko: "현재 버전", en: "Current Version", ja: "現在のバージョン")
    }

    public var updaterNotConfiguredHint: String {
        pick(
            ko: "서명된 정식 배포 앱(.app)에서 자동 업데이트를 사용할 수 있어요.",
            en: "Automatic updates are active in signed release builds.",
            ja: "自動アップデートは署名済みの正式版アプリで利用できます。"
        )
    }
}
