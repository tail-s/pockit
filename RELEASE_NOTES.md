## What's New in Pockit v1.0.1

### One-Click Re-Copy for Clipboard & Web Items
- **Instant Copy Button**: Stashed text snippets, web links, screenshots, and web images now show a compact **one-click copy** button next to `×` — click once to put the item right back into your macOS clipboard (`✓` pulse confirmation), while keeping regular local file & folder rows clean.
- **Full-Text Copy**: Copying a text snippet now copies the entire original text (no 80-character truncation).
- **Universal Image Paste**: Copying a screenshot or web image places both image data and file reference on the clipboard so `⌘V` works seamlessly across Slack, Notion, Mail, Messages, and Finder.
- **Smarter `⌘C`**: Pressing `⌘C` on a single selected clipboard/web item copies its native text, URL, or image directly.

### Build & Release Reliability
- Fixed an empty-array Bash compatibility issue in the Universal release build pipeline.

---

## Pockit v1.0.1 개선 사항 (한국어)

### 클립보드·웹 항목 원클릭 복사 추가
- **원클릭 재복사 버튼**: 주머니에 담아둔 **텍스트, 웹 링크, 스크린샷, 웹 이미지** 행에 `×` 옆 원클릭 복사 아이콘을 추가했습니다. 일반 파일·폴더·ZIP 행은 기존처럼 깔끔하게 유지됩니다.
- **텍스트 원문 전체 복사**: 긴 텍스트 메모도 80자 미리보기가 아닌 전체 원문 그대로 복사됩니다.
- **어디서나 `⌘V` 이미지 붙여넣기**: 스크린샷·웹 이미지를 복사할 때 이미지 데이터와 파일 URL을 함께 담아 슬랙·카카오톡·노션·메일·Finder 모두에서 바로 붙여넣을 수 있습니다.
- **단축키 `⌘C` 개선**: 클립보드·웹 항목 1개를 선택하고 `⌘C`를 눌러도 텍스트/URL/이미지로 자연스럽게 복사됩니다.

### 배포 파이프라인 안정화
- macOS GitHub Actions 환경에서 Universal(`.dmg` / `.zip`) 자동 서명·공증 빌드 호환성을 개선했습니다.

---

### Downloads (Apple-Notarized Universal · macOS 14+)
- **`Pockit-1.0.1-macos-universal.dmg`** — Recommended installer for both Apple Silicon (M1–M4) and Intel Macs
- **`Pockit-1.0.1-macos-universal.zip`** — Standalone `.app` archive
- **`Pockit-1.0.1-macos-universal.sha256`** — SHA-256 checksums
