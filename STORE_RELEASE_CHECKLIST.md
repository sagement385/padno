# SkyNote 스토어 실배포 가이드 (App Store · Google Play)

> **대상 플랫폼**: iPadOS (App Store) · Galaxy Tab / Android Tablet (Google Play)  
> **패키지 / 번들 ID**: `com.skynote.app.skynote`  
> **구독 상품 ID (StoreKit 2 · Google Play Billing)**:
> - 월간 Pro: `skynote_pro_monthly_5000` (₩5,000 / 월)
> - 연간 Pro: `skynote_pro_yearly_50000` (₩50,000 / 연)

---

## 1. 출시 전 필수 완료 항목 (코드베이스 내 적용 완료)

- [x] **오프라인 번들 손글씨 폰트 5종 (SIL OFL)**: `assets/fonts/` (`Gaegu`, `HiMelody`, `NanumPenScript`, `PoorStory`, `GowunDodum`) — 비행기 모드/오프라인 강의실에서도 폰트 깨짐·`SocketException` 없음
- [x] **브랜드 앱 아이콘 25종**: Android `mipmap-*`, iOS `AppIcon.appiconset` (iPad 152px/167px, App Store 1024px 포함), Web 아이콘 생성 완료
- [x] **Apple Privacy Manifest (`ios/Runner/PrivacyInfo.xcprivacy`)**: `UserDefaults (CA92.1)`, `FileTimestamp (C617.1)`, `DiskSpace (E174.1)`, `NSPrivacyTracking=false` 선언 및 `ios/Runner.xcodeproj/project.pbxproj` Resources 빌드 단계 연결 완료
- [x] **iOS 멀티태스킹 / 권한 (`ios/Runner/Info.plist`)**: `UIRequiresFullScreen=false` (iPad Split View / Slide Over 지원), `ITSAppUsesNonExemptEncryption=false`, 마이크·음성인식·카메라·사진첩 한국어 권한 설명 완비
- [x] **Android 릴리스 보안 (`AndroidManifest.xml`, `build.gradle.kts`, `proguard-rules.pro`)**: `minSdk=24`, R8 코드 난독화·리소스 축소(`isMinifyEnabled=true`, `isShrinkResources=true`), 릴리스 HTTPS 전용(`usesCleartextTraffic`는 `src/debug/`에만 한정), 태블릿 멀티윈도우(`resizeableActivity=true`)
- [x] **법률·스토어 심사 컴플라이언스**:
  - Apple Guideline `5.1.2(i)`: 최초 AI 사용 전 제3자 AI(`Google Gemini API`) 전송 항목 명시적 동의 + **오프라인 전용 사용** 선택권 제공
  - Apple Guideline `1.2`: 모든 AI Ghost Ink 카드에 **부적절 출력 신고 및 즉시 숨김** 버튼 제공
  - Apple Guideline `3.1.1 / 3.1.2`: 공식 IAP (`in_app_purchase`), **구매 복원**, 자동갱신·해지 고지, 월 35시간 Fair Usage Cap 투명 안내
  - Apple Guideline `5.1.1(v)`: 설정 화면 내 **모든 로컬 데이터 영구 삭제(초기화)** 제공
  - 대한민국 법률: 통신비밀보호법(본인 수강 확인 + 상시 빨간 `REC` 표시), 저작권법 제30조(사적 복제 한정 · PDF 개인 학습 워터마크), 개인정보보호법(On-Device STT · 국외 이전 고지), 전자상거래법(7일 청약철회 안내)

---

## 2. Google Play Console (Galaxy Tab) 배포 절차

### Step 1. 릴리스 서명 키스토어 생성 (최초 1회)
```powershell
& "C:\Users\home\AppData\Local\SkyNoteTools\jdk17\jdk-17.0.21.1+2\bin\keytool.exe" `
  -genkey -v -keystore C:\Users\home\skynote-upload-keystore.jks `
  -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias skynote-upload
```

### Step 2. `android/key.properties` 작성 (Git 커밋 금지!)
`android/key.properties.example`을 복사해 실제 비밀번호와 경로를 입력합니다:
```properties
storePassword=<실제_키스토어_비밀번호>
keyPassword=<실제_키_비밀번호>
keyAlias=skynote-upload
storeFile=C:\\Users\\home\\skynote-upload-keystore.jks
```

### Step 3. 서명된 Google Play App Bundle (`.aab`) 빌드
```powershell
flutter build appbundle --release
```
생성 결과: `build/app/outputs/bundle/release/app-release.aab`

### Step 4. Google Play Console 등록 체크리스트
1. **앱 만들기** → 패키지명 `com.skynote.app.skynote`
2. **수익 창출 → 구독**에서 아래 2개 상품 생성 (한국 기준가):
   - `skynote_pro_monthly_5000` : ₩5,000 / 월 (자동 갱신, 무료 체험 7일 선택 가능)
   - `skynote_pro_yearly_50000` : ₩50,000 / 연 (자동 갱신)
3. **데이터 보안(Data Safety) 설문**:
   - 로컬 저장(음성/필기 스트로크): 수집 안 함 (기기 내 저장)
   - AI 코파일럿 활성화 시 텍스트 요약 조각: `앱 기능` 목적, 암호화 전송(HTTPS), 모델 학습 미사용, 기기 내 즉시 삭제 가능
4. **대형 화면 / 태블릿 폼팩터 최적화**:
   - Galaxy Tab S9 11" / S9+ 12.4" / S9 Ultra 14.6" 가로·세로 스크린샷 업로드 (`app-release.aab` 업로드 후 프로덕션/내부 테스트 출시)

---

## 3. Apple App Store Connect (iPadOS) 배포 절차

Windows 환경에서는 Apple Xcode 서명이 불가하므로, 프로젝트 루트에 포함된 [`codemagic.yaml`](codemagic.yaml)과 [`ios/ExportOptions.plist`](ios/ExportOptions.plist)를 이용해 클라우드 macOS(M2)에서 1클릭 서명 빌드·업로드를 수행합니다.

### Step 1. App Store Connect 설정
1. 번들 ID `com.skynote.app.skynote` 등록 (Apple Developer Portal)
2. **구독 그룹 (`SkyNote Pro`)** 생성 후 아래 2개 자동갱신 구독 상품 등록:
   - `skynote_pro_monthly_5000` (₩5,000 / 1개월)
   - `skynote_pro_yearly_50000` (₩50,000 / 1년)
3. **앱 개인정보 보호(Privacy Nutrition Labels)**:
   - 추적(Tracking): **아니요**
   - 수집 데이터: `기타 사용자 콘텐츠` (AI 코파일럿 동의 시 텍스트 조각 전송 — 사용자 신원에 연결 안 됨, 앱 기능 목적 한정)
   - `PrivacyInfo.xcprivacy`가 이미 `Runner` 리소스에 포함되어 ITMS-91053 자동 통과

### Step 2. Codemagic CI/CD 연동 (macOS 없이 iPad `.ipa` 배포)
1. 본 저장소를 GitHub/GitLab에 푸시하고 [Codemagic](https://codemagic.io)에 연결
2. Codemagic에서 App Store Connect API Key 연동 후 `skynote-ios-appstore` 워크플로우 실행
3. 생성된 `.ipa`가 TestFlight / App Store Connect로 자동 업로드됨 (iPad Pro 13"·11" 스크린샷 첨부 후 심사 제출)

---

## 4. 백엔드 API 운영 배포 (PyMuPDF PDF 빈칸 파서 + SymPy 수식 채점)

SkyNote 앱은 **백엔드 없이도 100% 오프라인 작동**(Pure-Dart CV 빈칸 탐지 + 오프라인 수식 정규화)하지만, 63p 강의안 정밀 벡터 분석과 SymPy 기호 연산 채점을 운영 환경에 제공하려면 `backend/` 폴더를 Cloud Run 또는 Railway에 HTTPS로 배포합니다.

```bash
# backend/ 컨테이너 실행 예시 (HTTPS 도메인 연결 후 앱 설정의 파서 URL에 입력)
uvicorn server:app --host 0.0.0.0 --port 8080
```
- `GET /health` — 상태 확인
- `POST /api/parse-pdf` — PyMuPDF 벡터 밑줄·수식 여백·예제 슬라이드 좌표 추출 + 전공 용어 사전 추출
- `POST /api/grade-math` — SymPy 기호 동치 채점 (`0.622*p_v/(p-p_v)` ≡ `(18.015/28.97)*p_v/(p-p_v)`)
- **프로덕션 보안 주의**: 릴리스 빌드(`AndroidManifest.xml`)는 **HTTPS만 허용**하므로 반드시 TLS(`https://api.skynote.app`)로 배포하세요.
