# Padno — Apple App Store 무료 1차 출시 실행 가이드 (1~4단계)

이 문서는 **Windows 환경에서 Mac 없이** `Padno` (`com.padno.app`) 1.0 무료 버전을 Apple App Store에 등록하고 심사를 통과하기 위한 **복사·붙여넣기용 제출 패키지**입니다.

---

## 앱 기본 규격 (코드·설정 반영 완료)

| 항목 | 적용된 값 |
| :--- | :--- |
| **앱 표시 이름** | `Padno` |
| **Bundle ID (iOS / iPadOS)** | `com.padno.app` |
| **Application ID (Android)** | `com.padno.app` |
| **버전 / 빌드 번호** | `1.0.0` (`+1`) |
| **가격 / 수익화 상태** | **무료 앱 (`PadnoConfig.enablePaidSubscriptions = false`)** — 유료 구독/페이월 UI 전면 숨김 |
| **고객지원 이메일** | `geonugjo506@naver.com` |
| **앱 아이콘** | 1024×1024 및 iOS 15종 전체 교체 완료 (컨셉 A: 만년필 닙 + 접힌 노트 + 코발트 잉크 곡선) |
| **수출 규정 (`ITSAppUsesNonExemptEncryption`)** | `false` (표준 HTTPS 암호화만 사용 → 별도 암호화 서류 면제) |
| **개인정보 매니페스트 (`PrivacyInfo.xcprivacy`)** | `NSPrivacyTracking = false`, `UserDefaults(CA92.1)` / `FileTimestamp(C617.1)` / `DiskSpace(E174.1)` 선언 완료 |

---

## 1단계: Apple Developer Program 등록 및 Bundle ID 생성

1. **Apple Developer 가입** (이미 진행 중이거나 본인 Apple ID 로그인):
   - <https://developer.apple.com/programs/> 접속 → 본인 명의 Apple ID(2단계 인증 켜짐) 로그인 → 연간 \$99 결제 (보통 1~3일 내 승인).
2. **App ID(Bundle ID) 등록**:
   - [Apple Developer Portal → Certificates, Identifiers & Profiles → Identifiers](https://developer.apple.com/account/resources/identifiers/list)
   - `+` → **App IDs** → **App** 선택
   - Description: `Padno`
   - Bundle ID (Explicit): **`com.padno.app`** → Register
3. **App Store Connect 새 앱 생성**:
   - <https://appstoreconnect.apple.com> → **나의 앱** → `+` → **신규 앱**
   - 플랫폼: `iOS` (iPad 포함)
   - 이름: **`Padno`**
   - 기본 언어: `한국어`
   - 번들 ID: **`com.padno.app`**
   - SKU: `padno-app-001`
   - 사용자 액세스: `전체 액세스`

---

## 2단계: GitHub Pages 무료 공개 URL 3종 활성화

이미 레포지토리의 `docs/` 폴더에 Apple 심사 규격을 충족하는 한/영 웹페이지 3종이 생성되어 있습니다:
- `docs/index.html` — 고객지원 페이지 (`geonugjo506@naver.com`)
- `docs/privacy.html` — 개인정보처리방침 (한/영, `PrivacyInfo.xcprivacy`와 100% 일치)
- `docs/terms.html` — 서비스 이용약관 / EULA (한/영, 1.0 무료 배포 기준)

### 배포 방법 (3분, 무료)
1. GitHub에 `padno` 저장소 생성 후 현재 프로젝트를 push 합니다. *(주의: `.gitignore`에 의해 `backend/.env`는 절대 올라가지 않습니다.)*
2. GitHub 저장소 → **Settings → Pages** → Build and deployment:
   - Source: **Deploy from a branch**
   - Branch: **`main`** / Folder: **`/docs`** → Save
3. 1~2분 뒤 아래 3개 URL이 HTTPS로 자동 활성화됩니다 (`<아이디>`를 본인 GitHub 아이디로 교체):
   - **지원 URL**: `https://<아이디>.github.io/padno/`
   - **개인정보처리방침 URL**: `https://<아이디>.github.io/padno/privacy.html`
   - **이용약관 URL**: `https://<아이디>.github.io/padno/terms.html`
4. 활성화 후 `lib/config/app_config.dart`의 URL 3줄도 본인 `<아이디>`로 맞추면 완벽합니다.

---

## 3단계: Windows에서 Mac 없이 iOS `.ipa` 빌드·업로드 (Codemagic)

프로젝트 루트의 `codemagic.yaml`에 **`padno-ios-appstore`** 워크플로우가 완성되어 있습니다 (월 500분 무료 M2 Mac 빌드 포함).

1. **App Store Connect API 키 발급** (1회):
   - App Store Connect → **사용자 및 액세스 → 통합 → App Store Connect API** → `+` 키 생성 (역할: `App Manager`)
   - 발급된 `Issuer ID`, `Key ID`, `.p8` 파일 다운로드.
2. **Codemagic 연동**:
   - <https://codemagic.io> 가입 (GitHub 로그인) → `padno` 저장소 추가
   - **Teams → Integrations → App Store Connect**에 키 이름 `padno_asc`로 위 3가지 정보 입력.
3. **원클릭 빌드 & TestFlight 자동 업로드**:
   - `padno-ios-appstore` 워크플로우 실행 (`Start new build`)
   - 자동으로 `flutter analyze` → `flutter test` → 서명된 `.ipa` 빌드 → App Store Connect **TestFlight**에 업로드됩니다!
4. 업로드가 완료되면 본인 iPad에 **TestFlight** 앱을 설치해 실기기에서 필기·PDF·테마·설정을 최종 확인합니다.

---

## 4단계: App Store Connect 복붙용 메타데이터

### 한국어 (기본 언어)
- **앱 이름**: `Padno`
- **부제 (30자 이내)**: `정밀 필기 & PDF 강의 노트`
- **프로모션 텍스트 (170자 이내)**:
  > Apple Pencil의 미세한 필압과 곡선을 부드럽게 표현하는 태블릿 노트. PDF 강의안 주석, 자석 정밀 자, 맞춤형 종이 테마를 오프라인에서 가볍고 안전하게 사용해 보세요.
- **설명**:
  ```text
  Padno는 iPad와 Apple Pencil 사용자를 위해 설계된 정밀 디지털 필기 노트 앱입니다.

  ■ 자연스럽고 정밀한 필기 엔진
  - G-펜, 볼펜, 붓펜, 2B 연필, 자동 직선 형광펜 지원
  - 한글 직각 꺾임은 또렷하게 유지하면서 곡선은 매끄럽게 보정
  - 2D HSV 색상·불투명도 조절과 4종 팔레트 컬렉션
  - 15° 각도 스냅과 자석 직선 보정을 지원하는 정밀 자(Ruler)

  ■ PDF 강의안 및 학습 도구
  - PDF 강의안 불러오기 및 연속 세로 스크롤 보기
  - 참고 사진·도표 삽입 및 반투명 트레이싱
  - 시험 핵심 내용 가림막(빈칸 암기) 모드 및 오프라인 PDF 내보내기

  ■ 다양한 종이 테마
  - 순백 스튜디오, 따뜻한 크림지, 만화 원고지, 공학 청사진, 빈티지 크래프트 등 8종 기본 테마
  - 모눈, 도트, 코넬, 아이소메트릭 등 7종 용지 패턴 및 AI 맞춤 테마 생성

  ■ 프라이버시 우선 설계
  - 회원가입 없이 기기 내부에만 안전하게 저장
  - 광고 추적 없음, 원할 때 설정에서 모든 로컬 데이터 즉시 초기화 가능
  ```
- **키워드 (100자 이내)**: `필기,노트,PDF,아이패드,애플펜슬,공부,강의노트,다이어리,드로잉,만화원고지,자,테마`
- **카테고리**: 기본 `생산성(Productivity)` / 보조 `교육(Education)`
- **연령 등급**: `4+` (모든 항목 '없음' 선택)

### English (Optional Secondary Localization)
- **Name**: `Padno`
- **Subtitle**: `Precision Ink & PDF Notes`
- **Keywords**: `notes,handwriting,pdf,stylus,sketch,study,ruler,paper,notebook,ipad`

### 앱 개인 정보 보호 (Privacy Nutrition Label) 답변표
- **데이터 수집 여부**:
  - 기본 100% 오프라인 사용 시 수집 없음.
  - 선택형 외부 AI 기능(사용자 사전 동의 후 BYOK 연결) 포함 기준으로 `기타 사용자 콘텐츠(Other User Content)` 선택 시:
    - 용도: **앱 기능(App Functionality)**
    - 사용자 신원 연결: **아니요 (Not Linked)**
    - 추적에 사용: **아니요 (Not Used for Tracking)**
- **수출 규정**: `아니요 (No)` (`ITSAppUsesNonExemptEncryption = false` 설정됨)

### App Review 심사관 안내 노트 (복붙용 — English)
```text
Hello App Review Team,

Padno 1.0 is a completely free, local-first tablet note-taking app with no login required and no in-app purchases enabled in this release.

How to test core features immediately offline:
1. Open the sample notebook ("12th week Applied Thermodynamics") or tap "새 노트 만들기" to create a new notebook.
2. Draw with G-Pen, Ballpoint, 2B Pencil, Brush Pen, or Highlighter from the floating side tool rail. Tap the active pen icon again to adjust colors, opacity, and stroke width.
3. Tap the Ruler icon to test magnetic straightedge drawing, or the Photo icon to insert and trace over reference images.
4. Tap the top-right Grid icon to switch Dark Mode, Left/Right tool rail, Paper Themes, or Pen Feel settings.
5. Optional AI features require explicit user opt-in consent before any data leaves the device, and an API key is completely optional—all core note-taking, PDF import/export, ruler, and theme features work 100% offline.

Support Contact: geonugjo506@naver.com
Thank you!
```

---

## 준비된 iPad 13인치 스토어 스크린샷 (`docs/screenshots/`)

App Store Connect의 **iPad 13인치 디스플레이 (`2752 × 2064` px 또는 `2064 × 2752` px)** 슬롯에 그대로 업로드할 수 있는 고해상도 스크린샷 5장이 `docs/screenshots/`에 자동 저장됩니다:
1. `01_library.png` — Padno 라이브러리 & 신규 콘셉트 A 로고 홈 화면 (`2752×2064` RGB)
2. `02_settings.png` — 미니멀 설정 화면 (오프라인 기본 · 고객지원 · 데이터 초기화)
3. `03_editor_ink.png` — 강의안 PDF + 정밀 곡선 필기 & 인라인 AI 신고/확정 컨트롤
4. `04_ruler_flyout.png` — 자석 정밀 자(`0.0°`) 직선 스냅 + 펜/색상/불투명도 팔레트
5. `05_dark_mode.png` — 야간 다크 페이퍼 모드 & 자동 잉크 반전 화면
