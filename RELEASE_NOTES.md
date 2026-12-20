## What's New in Pockit v1.1.1

### Security & Privacy Hardening
- **Zero-Cookie, Zero-Cache Web Image Downloads**: Dragged web image URLs now download through an ephemeral session with cookies and disk caching completely disabled.
- **Streaming Size Cap & Image Header Validation**: Downloads enforce a strict 25 MB streaming limit (aborting oversized responses immediately), validate image magic bytes (PNG, JPEG, GIF, WebP, TIFF, BMP, HEIC/AVIF), and block redirects to loopback or link-local hosts.
- **Stricter Staging Path & Archive Guards**: Hardened temporary staging directory prefix boundary checks and ZIP filename guards.

---

## Pockit v1.1.1 개선 사항 (한국어)

### 보안 및 개인정보 보호 강화
- **웹 이미지 다운로드 쿠키·캐시 완전 차단**: 웹 이미지 URL을 내려받을 때 쿠키를 보내지 않고 디스크 캐시도 남기지 않는 임시 세션(`ephemeral`)을 사용합니다.
- **스트리밍 용량 제한 및 이미지 헤더 검증**: 25MB를 초과하는 응답은 수신 도중 즉시 중단하며, 실제 이미지 매직 바이트(PNG/JPEG/GIF/WebP/TIFF/BMP/HEIC/AVIF) 검증 및 로컬/내부 주소로의 리다이렉트 차단을 적용했습니다.
- **임시 폴더 경로 경계 및 ZIP 파일명 방어 강화**: 임시 스테이징 삭제 경로 경계 검사와 ZIP 압축 시 특수 파일명 방어 가드를 보강했습니다.

---

### Downloads (Apple-Notarized Universal · macOS 14+)
- **`Pockit-1.1.1-macos-universal.dmg`** — Recommended installer for both Apple Silicon (M1–M4) and Intel Macs
- **`Pockit-1.1.1-macos-universal.zip`** — Standalone `.app` archive
- **`appcast.xml`** — Sparkle 2 automatic update feed
