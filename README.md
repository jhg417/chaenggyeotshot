<p align="center">
  <img src="assets/branding/app_logo.png" width="96" alt="챙겼샷 여행 가방 로고">
</p>

# 챙겼샷

**떠나는 순간부터, 돌아오는 순간까지.**

## 앱 소개

챙겼샷은 출발할 때 찍은 짐 사진으로 준비물 목록을 만들고, 돌아오는 날 같은 목록으로 빠뜨린 물건을 확인하는 **Android 여행 앱**입니다. Flutter와 Dart로 개발했습니다.

예를 들어 출발 전에 충전기를 챙겼다고 체크해도 복귀 목록에는 미완료로 남습니다. 숙소에서 다시 사진을 찍어 충전기가 보이는지 대조한 뒤, 실제로 가방에 넣었을 때 직접 체크합니다. 사진에 물건이 보인다는 이유로 준비가 완료되지는 않습니다.

| 사진에서 찾은 후보 | 물건별 사진 판정 근거 | 여행별 점검 기록 |
| :---: | :---: | :---: |
| <img src="docs/screens/candidates.png" width="225" alt="발견한 준비물의 이름과 수량을 검토하는 화면"> | <img src="docs/screens/verdict.png" width="225" alt="복귀 사진별로 칫솔의 인식 근거를 확인하는 화면"> | <img src="docs/screens/finalHistory.png" width="225" alt="날짜별 출발 및 복귀 점검 내역"> |

화면 예시는 테스트 여행과 합성 사진, 모의 AI 응답으로 촬영했습니다.

## 핵심 기능

| 탭 | 할 수 있는 일 |
| --- | --- |
| **여행 요약** | 여행지와 일정, 출발까지 남은 날, 여행 일차와 준비율을 확인합니다. 예보에서 날짜와 시간을 고르면 날씨에 맞는 준비물을 추천합니다. |
| **내 여행** | 여행지를 검색하고 일정과 표지를 정합니다. 이전 여행에서 필요한 물품을 골라 가져오거나 공유받은 목록을 복사합니다. |
| **준비물** | 직접 입력하거나 사진에서 찾은 후보를 검토해 등록합니다. 카테고리·미완료 필터, 이름·메모 검색, 중요 표시를 이용하고 출발·복귀를 따로 체크합니다. |
| **점검 기록** | 저장 시점의 체크 상태, 사진 사본과 AI 판정 근거를 다시 봅니다. 현재 목록을 수정해도 과거 기록은 유지됩니다. |
| **여행 도우미** | 여행지와 선택한 시간의 날씨를 바탕으로 질문하고, 추천받은 물품을 골라 목록에 추가합니다. 대화는 여행별로 기기에 저장됩니다. |

### 동행자와 공유하기

**내 여행 → 여행 카드 더보기 → 체크리스트 공유**에서 목적에 맞게 선택합니다.

- **함께 체크하기**로 별도 공동 목록을 만듭니다. 초대 링크는 발급 후 48시간 안에 한 번만 사용할 수 있습니다. 참여자의 변경이 실시간으로 반영되며 개인 사진, 메모, AI 판정, 점검 기록은 공동 목록에 포함하지 않습니다.
- **복사용 링크 보내기**로 여행명과 선택한 물품의 이름·수량을 전달합니다. 받은 사람은 자기 여행에 복사해 별도로 체크합니다. 복사용 링크에는 일회용 초대의 만료 규칙이 적용되지 않습니다.
- **텍스트로 보내기**로 현재 단계의 준비물과 체크 상태를 전달합니다. 메모 포함 여부는 사용자가 선택합니다.

## 실행 방법

이 저장소는 Android 앱으로 구성되어 있습니다. 개발 환경은 Flutter 3.47.5, Dart 3.13.4, Android Studio와 Android SDK를 사용했습니다. 아래 명령은 Windows PowerShell 기준입니다.

### 1. 프로젝트 준비

기존 작업 폴더가 있다면 그 폴더에서 시작합니다. 처음 내려받을 때는 앱 개발 브랜치를 지정합니다.

```powershell
git clone --branch feat/auth-sqlite-trips https://github.com/jhg417/chaenggyeotshot.git
cd chaenggyeotshot
flutter doctor -v
flutter pub get
flutter devices
```

### 2. Firebase 계정 설정 없이 로컬에서 실행

개인 자료가 없는 Android 가상 기기를 실행합니다. 로컬 공유 시험에는 Node.js 22와 Java 21을 사용합니다. 프로젝트 루트에서 터미널 두 개를 엽니다.

**터미널 1**에서 Firebase의 인증·Firestore·Hosting 에뮬레이터를 실행한 채 둡니다.

```powershell
npm.cmd --prefix shared_backend ci
.\shared_backend\run_emulators.ps1
```

**터미널 2**에서 시험용 앱을 실행합니다. 기기 ID는 `flutter devices` 결과에 맞게 바꿉니다.

```powershell
$device = "emulator-5554"
flutter run -d $device --debug --target=lib/main.dart --dart-define=USE_AUTH_EMULATOR=true --dart-define=USE_SHARED_EMULATORS=true --dart-define=ENABLE_SHARED_CHECKLISTS=true --dart-define=ENABLE_FIREBASE_AI=false --dart-define=ENABLE_NONCOMMERCIAL_WEATHER=false
```

이 조합은 `.sharedemulator` 패키지와 별도 시험 DB를 사용합니다. 앱에서 테스트 계정을 만든 뒤 **새 여행 → 준비물 직접 추가 → 출발 체크 → 복귀 점검 → 기록 저장** 순서로 확인할 수 있습니다. 실제 AI와 날씨 조회는 꺼집니다. Android 가상 기기에서 PC로 연결하는 기본 주소는 `10.0.2.2`입니다. 포트와 두 계정 시험 절차는 [공유 개발 안내](shared_backend/README.md)에 있습니다.

### 3. Firebase 프로젝트에 연결해 실행

1. Firebase Authentication에서 이메일·비밀번호 로그인을 설정하고 Android 앱 패키지 `com.example.chaenggyeotshot`을 확인합니다.
2. 프로젝트에 맞는 `google-services.json`을 준비합니다. 루트에 `firebase.local.json`이 이미 있다면 변환은 건너뜁니다.
3. 먼저 AI와 실시간 공유를 끈 상태로 로그인과 개인 목록을 확인합니다.

```powershell
.\tool\configure_firebase.ps1 -GoogleServicesJson "$env:USERPROFILE\Downloads\google-services.json"
flutter run -d $device --debug --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=false --dart-define=ENABLE_SHARED_CHECKLISTS=false
```

> **기존 자료가 있는 기기**에서는 앱을 제거하거나 데이터를 지우지 마세요. 같은 패키지와 서명인지 확인하고 보존본을 확보한 뒤 [데이터 유지 업데이트 절차](docs/FIREBASE_AI_SETUP.md#데이터가-있는-기기-업데이트)를 따르세요. 개인 여행과 사진은 기기에 저장되며 다른 휴대폰에 로그인해도 자동 복원되지 않습니다.

## 모델 및 환경설정

### 사진 분석과 여행 도우미

두 기능 모두 Firebase AI Logic의 Gemini Developer API 경로를 사용합니다. 코드에 지정된 모델은 **`gemini-3.5-flash-lite`**, 추론 설정은 **`ThinkingLevel.minimal`**입니다. [모델 상수](lib/features/analysis/analysis_models.dart)와 [요청 구현](lib/features/analysis/firebase_analysis_gateway.dart)에서 확인할 수 있습니다.

- **사진 분석**은 사용자가 전송을 확인한 뒤 사진 1~3장을 한 요청으로 보냅니다. 분석용 사본은 긴 변을 최대 1,024px로 줄입니다. 한 번에 최대 20개 후보를 찾거나 선택한 물품 최대 20개를 대조합니다. 수량 확인과 실제 수납·회수 체크는 별개입니다.
- **도우미**는 전송 화살표를 누르면 바로 질문을 보냅니다. 입력창 위 **Google AI에 보내는 정보**에서 여행지·일정·날씨와 함께 보낼 최근 대화를 볼 수 있습니다. 준비물 이름은 직접 선택한 경우에만 이번 전송에 최대 20개 포함됩니다.
- **인증**은 Firebase Authentication, 앱 검증은 App Check를 사용합니다. AI를 켜기 전에 Firebase AI Logic과 App Check를 설정하세요. Android 디버그 빌드는 등록한 개발 기기, 릴리스 빌드는 Play Integrity를 사용합니다. [AI 연결 안내](docs/FIREBASE_AI_SETUP.md)에서 설정과 제한을 확인하세요.

### 실행 옵션

[설정 예시](firebase.example.json)에 있는 `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_PROJECT_ID`는 Firebase Android 클라이언트 값입니다. 별도의 Gemini API 키나 서비스 계정 비밀 키를 앱에 넣지 않습니다. 로컬 설정 파일과 서명 키는 Git에 올리지 않습니다.

| 빌드 설정 | 기본값 | 역할 |
| --- | --- | --- |
| `ENABLE_FIREBASE_AI` | `false` | 사진 분석과 도우미를 켭니다. 인증 에뮬레이터에서는 비활성화됩니다. |
| `ENABLE_NONCOMMERCIAL_WEATHER` | 디버그·프로파일에서 켜짐, 릴리스에서 꺼짐 | 비상업용 Open-Meteo 여행지 검색과 예보 조회를 사용합니다. |
| `ENABLE_SHARED_CHECKLISTS` | `false` | Firestore 실시간 공동 목록을 켭니다. |
| `SHARED_INVITE_HOST` | `invite.chaenggyeotshot.invalid` | 운영 공유에 사용할 검증된 HTTPS 호스트입니다. Android 앱 링크와 일치해야 합니다. |
| `USE_AUTH_EMULATOR` | `false` | 디버그에서 로컬 인증을 사용합니다. 이 값만 켜면 일반 앱의 저장 경로를 사용합니다. |
| `USE_SHARED_EMULATORS` | `false` | 로컬 인증과 실시간 공유도 함께 켜야 합니다. 별도 앱과 시험 저장소를 사용합니다. |

옵션은 빌드 시 적용됩니다. 바꾼 뒤에는 앱을 완전히 다시 빌드합니다. [초기화 코드](lib/bootstrap.dart)와 [날씨 설정](lib/features/travel_tools/travel_weather_service.dart)이 실제 기본값의 기준입니다.

### 개인 휴대폰용 APK

기존 프로젝트 설정과 일치하는 서명 키가 있는 개발 환경에서만 아래 스크립트를 사용합니다. 개인 비상업용 날씨, AI와 실시간 공유를 켜고 패키지·서명·초대 호스트를 검사합니다.

```powershell
.\tool\build_phone.ps1 -Mode release -AndroidSdk "$env:LOCALAPPDATA\Android\Sdk"
```

결과 파일은 `outputs/chaenggyeotshot-phone-release.apk`입니다. 이 스크립트는 기기에 설치하거나 Firebase에 배포하지 않습니다. 현재 개인용 빌드는 기존 앱 업데이트를 위해 개발 서명을 사용합니다. 스토어 출시에는 별도 서명 설정이 필요합니다.

## 검증

```powershell
flutter analyze
flutter test --no-pub --concurrency=2
.\shared_backend\run_emulators.ps1 -Test
```

마지막 명령은 터미널 1의 에뮬레이터를 종료한 뒤 실행합니다. Flutter 기본 테스트에서는 모의 AI 응답을 사용합니다. 구형 DB 보존 시험 한 건은 `PHOTO_MIGRATION_SNAPSHOT`에 v4 DB 사본 경로를 지정했을 때만 실행됩니다. 실기기 인증, 실제 AI 응답과 두 휴대폰 간 동기화는 로컬 테스트와 별도로 확인해야 합니다.

## 코드와 문서

| 위치 | 역할 |
| --- | --- |
| [여행과 준비물](lib/features/trips/) | 여행 선택, 일정, 표지, 점검 화면과 SQLite v16 저장소 |
| [사진](lib/features/photos/) · [묶음](lib/features/bundles/) · [판정 검토](lib/features/open_items/) | 사진 보관, 분석 대상 선택, 후보 검토와 근거 확인 |
| [저장 보호](lib/features/storage/) · [점검 기록](lib/features/records/) | DB 구조 검증, 복구 상태, 저장 당시 사진과 판정 관리 |
| [날씨](lib/features/travel_tools/) · [여행 도우미](lib/features/travel_assistant/) | 현지 예보, 추천, 여행별 문답과 질문 전송 |
| [동행자 공유](lib/features/shared_checklists/) · [Firestore 규칙](shared_backend/firestore.rules) | 참여 권한, 초대 수락과 단계별 공동 체크 |

[서비스 개요와 시스템 아키텍처](docs/SERVICE_OVERVIEW.md) · [공유 검증 기록](docs/SHARED_CHECKLIST_STATUS.md) · [사진 분석 구현](docs/OPEN_ITEM_RECOGNITION_STATUS.md) · [자료 보호와 복구](docs/STORAGE_RECOVERY_STATUS.md) · [로그인 배경 사진 출처](docs/AUTH_PHOTOS.md) · [제품 요구사항](PROJECT_CONTEXT.md)
