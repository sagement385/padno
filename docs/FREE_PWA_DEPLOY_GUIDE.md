# Padno — 0원 무료 HTTPS 아이패드 PWA 설치 가이드

Apple Developer(\$99/년) 결제 없이, **Mac 없이**, **7일 만료 없이**, **PC를 꺼도 학교·카페 어디서든** 아이패드 홈 화면 앱으로 평생 무료 사용하는 방법입니다.

---

## 방법 A (가장 쉬움 · 15초 · 터미널 불필요): Netlify Drop / Cloudflare Pages 드래그 앤 드롭

이미 배포용으로 헤더·리다이렉트까지 세팅된 폴더와 ZIP 파일이 준비되어 있습니다:
- 폴더: `padno_pwa_deploy/`
- 압축 파일: `padno_pwa_deploy.zip`

### 1) Cloudflare Pages (평생 무료 · 대역폭 무제한 · 최고 속도 추천)
1. <https://dash.cloudflare.com> 무료 가입/로그인 (신용카드 불필요)
2. 좌측 메뉴 **Workers & Pages → Create → Pages → Direct Upload** 선택
3. 프로젝트 이름에 `padno` 입력
4. **`padno_pwa_deploy` 폴더**(또는 `padno_pwa_deploy.zip`)를 브라우저에 **드래그 앤 드롭** → **Deploy site** 클릭!
5. 10초 뒤 생성되는 **`https://padno-xxx.pages.dev`** 주소 완성!

### 2) Netlify Drop (10초 컷)
1. <https://app.netlify.com/drop> 접속 (무료 가입)
2. **`padno_pwa_deploy` 폴더**를 점선 박스 안에 그대로 드래그 앤 드롭!
3. 즉시 생성되는 **`https://xxxx.netlify.app`** 주소 완성!

---

## 방법 B (터미널 1줄 · 30초): Vercel 원클릭 배포

PowerShell에서 프로젝트 폴더로 이동해 아래 1줄만 실행하세요:
```powershell
.\deploy_free_https.ps1
```
최초 1회 브라우저에서 GitHub/Google 로그인만 누르면 **`https://padno-xxx.vercel.app`** 주소가 바로 발급됩니다.

---

## 마지막: 아이패드에 진짜 앱처럼 설치하기 (10초)

1. 아이패드 **Safari**에서 위에서 발급된 **`https://...`** 주소를 엽니다.
2. 상단 **공유 버튼(□↑)** → **`홈 화면에 추가`** → **`추가`** 탭!
3. 이제 홈 화면에 **Padno 만년필 아이콘**이 생기고, 주소창 없는 전체화면 앱으로 **PC가 꺼져 있어도 · 오프라인에서도** 평생 무료로 필기하실 수 있습니다.

> **참고**: 작성한 모든 노트·PDF·사진은 아이패드 내부(IndexedDB)에 안전하게 저장됩니다.
