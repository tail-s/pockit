# Pockit 서명 · 공증(Notarization) · 정식 배포 가이드

Apple Developer Program을 구독 중이시라면, 아래 절차만으로 **Apple Silicon + Intel Universal 공증 완료 `.app` / `.zip` / `.dmg`**를 로컬 또는 GitHub Actions에서 원커맨드로 생성할 수 있습니다.

---

## 1. 로컬 맥북에서 바로 서명 + 공증 빌드하기

### ① 내 Developer ID 인증서 이름 확인
```bash
security find-identity -v -p codesigning
```
출력에서 `"Developer ID Application: Your Name (TEAMID)"` 문자열을 확인합니다.

### ② `notarytool` 키체인 프로필 1회 저장
Apple ID 관리 페이지(appleid.apple.com)에서 **앱 전용 암호(App-Specific Password)**를 발급받은 뒤 한 번만 등록해 두면 됩니다.
```bash
xcrun notarytool store-credentials "PockitNotary" \
  --apple-id "you@example.com" \
  --team-id "YOUR_TEAM_ID" \
  --password "xxxx-xxxx-xxxx-xxxx"
```

### ③ Universal + 공증 + ZIP + DMG 원커맨드 빌드
```bash
POCKIT_VERSION="1.0.0" \
POCKIT_UNIVERSAL=1 \
POCKIT_CREATE_DMG=1 \
POCKIT_CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
POCKIT_NOTARY_PROFILE="PockitNotary" \
./scripts/build-app.sh
```
완료되면 `dist/` 폴더에 공증 티켓이 스테이플링된 아래 산출물이 생성됩니다:
- `dist/Pockit.app`
- `dist/Pockit-1.0.0-macos-universal.zip`
- `dist/Pockit-1.0.0-macos-universal.dmg`
- `dist/Pockit-1.0.0-macos-universal.sha256`

---

## 2. GitHub Actions 태그 푸시로 자동 공증 릴리스하기

GitHub 저장소의 **Settings → Secrets and variables → Actions**에 아래 6개 Secret을 등록해 두면, `git tag v1.0.0 && git push origin v1.0.0`만 실행해도 자동으로 테스트 → Universal 빌드 → 서명 → 공증 → GitHub Releases 업로드가 완료됩니다.

| Secret 이름 | 값 |
|---|---|
| `DEVELOPER_ID_CERTIFICATE_BASE64` | 키체인에서 내보낸 `.p12` 파일을 `base64 -i cert.p12 \| pbcopy`로 인코딩한 문자열 |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | `.p12` 내보낼 때 설정한 암호 |
| `DEVELOPER_ID_IDENTITY` | `Developer ID Application: Your Name (TEAMID)` |
| `APPLE_ID` | Apple Developer 계정 이메일 |
| `APPLE_TEAM_ID` | 10자리 Apple Team ID |
| `APPLE_APP_PASSWORD` | 앱 전용 암호 |
| `SPARKLE_PUBLIC_ED_KEY` | Sparkle 2 EdDSA **공개 키** (앱의 `Info.plist`에 자동 주입) |
| `SPARKLE_EDDSA_PRIVATE_KEY` | Sparkle 2 EdDSA **개인 키** (릴리스 시 `appcast.xml` 서명에 사용) |

---

## 3. Sparkle 2 자동 업데이트용 EdDSA 키 1회 생성 방법

1. 프로젝트 폴더에서 Sparkle 공식 도구로 키 쌍을 생성합니다:
   ```bash
   .build/artifacts/sparkle/Sparkle/bin/generate_keys
   ```
   출력되는 **`SUPublicEDKey`** 문자열을 복사해 GitHub Secret **`SPARKLE_PUBLIC_ED_KEY`**에 등록합니다.
2. 개인 키를 내보내 GitHub Secret **`SPARKLE_EDDSA_PRIVATE_KEY`**에 등록합니다:
   ```bash
   .build/artifacts/sparkle/Sparkle/bin/generate_keys -x /tmp/sparkle_ed_private.key && \
   cat /tmp/sparkle_ed_private.key | pbcopy && \
   rm -f /tmp/sparkle_ed_private.key
   ```
   *(클립보드에 복사된 문자열을 `SPARKLE_EDDSA_PRIVATE_KEY`에 붙여넣기!)*
3. 이후 `v*` 태그를 푸시할 때마다 GitHub Actions가 자동으로 `appcast.xml`을 생성·서명해 릴리스에 첨부하며, 기존에 설치된 Pockit 앱은 `https://github.com/tail-s/pockit/releases/latest/download/appcast.xml`을 통해 자동으로 업데이트를 감지·설치합니다.

> Secret이 아직 등록되지 않은 상태에서도 `v*` 태그를 푸시하면 임시 서명(ad-hoc)으로 사전 릴리스가 정상 빌드됩니다.
