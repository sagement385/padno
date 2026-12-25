# Padno 아이패드 네이티브 앱(`.ipa`) 무료 설치 가이드 (0원 · 120Hz Apple PencilKit)

이 앱은 웹 브라우저(Safari/WASM)가 아닌 **아이패드 네이티브 Metal GPU + Apple `PencilKit`(`PKCanvasView`)**으로 직접 실행되어, 굿노트·노타빌리티·애플 기본 메모와 같은 **120Hz ProMotion + 240Hz 애플펜슬 예측 필기(~9ms)** 속도로 동작합니다.

---

## 1단계: GitHub에서 `Padno-iPad.ipa` 자동 빌드 및 다운로드

1. PowerShell에서 푸시 스크립트를 실행합니다:
   ```powershell
   & "C:\Users\home\.gemini\antigravity\scratch\skynote\push_ios_native.ps1"
   ```
2. GitHub의 **무료 macOS 빌드 서버(GitHub Actions)**가 약 5~7분 뒤 자동으로 `Padno-iPad.ipa`를 완성합니다.
   - 진행 상황 확인: https://github.com/sagement385/padno/actions
   - 완성 파일 1클릭 다운로드: https://github.com/sagement385/padno/releases/tag/ipad-latest

---

## 2단계: PC에서 무료로 아이패드에 설치하기 (택 1)

### 방법 A — **Sideloadly** (가장 쉬움 · 3분 완성, Windows 지원)
1. Windows PC에 공식 **Sideloadly** (`https://sideloadly.io`)와 **iTunes(Apple 기기 드라이버)**를 설치합니다.
2. 아이패드를 USB 케이블로 PC에 연결하고 아이패드 화면에서 **`이 컴퓨터 신뢰`**를 누릅니다.
3. Sideloadly를 실행하고:
   - 좌측 IPA 아이콘에 방금 받은 **`Padno-iPad.ipa`** 드래그
   - **Apple ID** 입력 (무료 개인 계정, 결제 필요 없음)
   - **`Start`** 클릭 → 약 30초 뒤 아이패드 홈 화면에 **Padno** 앱이 설치됩니다!
4. **7일 자동 갱신 팁**: Sideloadly에서 **Wi-Fi Refresh**를 켜두면 같은 와이파이에 있을 때 PC가 7일마다 자동으로 갱신해 줍니다.

### 방법 B — **SideStore** (최초 1회만 PC 연결, 이후엔 PC 없이 아이패드에서 1탭 갱신)
1. 최초 1회 PC로 아이패드에 **SideStore** (`https://sidestore.io`)를 설치합니다.
2. 아이패드 Safari에서 https://github.com/sagement385/padno/releases/tag/ipad-latest 에 들어가 `Padno-iPad.ipa`를 받아 **SideStore로 열기** → 바로 설치됩니다.
3. 이후에는 PC 없이도 아이패드 안에서 7일마다 1탭(또는 단축어 자동화)으로 계속 갱신해 영구 사용할 수 있습니다.

---

## 3단계: 아이패드 최초 실행 신뢰 허용 (10초)

1. 아이패드 **설정 → 일반 → VPN 및 기기 관리**로 이동
2. 본인 Apple ID 항목 선택 → **`신뢰`** 탭
3. 홈 화면의 **Padno** 아이콘을 실행하면 120Hz 네이티브 Apple PencilKit으로 바로 필기할 수 있습니다!
   - **팁**: 좌측 도구 칸의 펜슬 전용(팜 리젝션) 버튼을 켜면 `PKCanvasView.drawingPolicy = .pencilOnly`가 활성화되어 애플펜슬로 필기하면서 손가락으로 부드럽게 스크롤/확대할 수 있습니다.
