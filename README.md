# 챙겼샷

여행 출발 전 준비와 숙소 퇴실 전 회수를 같은 목록으로 점검하는 Flutter/Dart Android 앱입니다. 제품 요구사항은 [PROJECT_CONTEXT.md](PROJECT_CONTEXT.md), 개발 작업 지침은 [AGENTS.md](AGENTS.md)를 따릅니다.

## 현재 구현

- Firebase Authentication 이메일·비밀번호 회원가입, 로그인, 로그아웃 및 인증 상태 복원
- 여행 생성·조회·이름 수정·삭제
- 준비물 이름·수량·메모 등록·조회·수정·삭제
- 출발·복귀 독립 체크·해제, 단계 대상 기준 진행률, 전체/미완료 필터와 자동 저장
- 복귀 대상 제외·재포함, 여행 중 구입한 복귀 전용 준비물 추가·수정·삭제
- 점검 시점 기록 저장·전체/여행별/출발·복귀별 조회·읽기 전용 상세·확인 후 기록 삭제
- UID별 SQLite 데이터 분리, 앱 재실행 후 로컬 데이터 보존
- 입력 검증, 저장 중 중복 제출 방지, 실패 시 입력 유지, 오류 재시도

사진·AI 분석과 해당 결과를 포함한 기록 확장은 이후 구현할 필수 기능입니다. 사진에서 물품이 확인되는 것과 실제로 챙긴 것은 다르며, 최종 완료는 사용자가 직접 체크한다는 제품 규칙을 유지합니다.

**Firebase Android 클라이언트 설정을 연결했습니다.** 사용자가 다운로드한 설정에서 프로젝트 `chaenggyeotshot`과 Android 패키지 `com.example.chaenggyeotshot`을 확인하고 `firebase.local.json`을 생성했습니다. 사용자가 앱에서 회원가입 후 준비물 수동 등록까지 정상 동작한다고 확인했습니다. 실행 시 아래 옵션이 필요합니다. 설정 없이 실행하면 시작 실패·재시도 화면을 표시합니다. 여행 데이터는 현재 기기에 저장되며 다른 기기와 동기화되지 않습니다. 로그아웃은 로컬 여행을 삭제하지 않습니다. 앱 데이터 삭제·앱 제거 시 로컬 자료를 잃을 수 있습니다.

## 프로젝트 열기

Android Studio에서 기존 프로젝트 대신 다음 폴더를 엽니다.

`C:\Users\std66\Documents\ChatGPT\APP_PROJECT26`

기존 프로젝트와 Git 기록을 복사했으며 원본은 보존했습니다. 작업 브랜치는 `feat/auth-sqlite-trips`입니다. 원격 저장소로 전송하지 않았습니다.

Flutter 3.47.5 / Dart 3.13.4에서 확인했습니다. Android만 구성되어 있으므로 실행 기기는 연결한 Android 휴대폰 또는 Android 에뮬레이터를 선택합니다.

```powershell
flutter pub get
flutter devices
```

Firebase·SQLite는 네이티브 플러그인이므로 이번 변경 후에는 실행을 완전히 종료하고 다시 시작합니다.

## Firebase 실제 계정 연결

1. [Firebase 콘솔](https://console.firebase.google.com/)에서 프로젝트를 만듭니다. 약관 동의는 계정 소유자가 확인합니다. 이 앱은 Google Analytics, Firestore, 결제 설정이 필요하지 않습니다.
2. 프로젝트의 **Authentication → 시작하기 → 로그인 방법**에서 **이메일/비밀번호**를 활성화하고 저장합니다. 이메일 링크 로그인은 이번 범위가 아닙니다.
3. 프로젝트 설정에서 Android 앱을 등록합니다. 패키지 이름은 **`com.example.chaenggyeotshot`**입니다. 이메일 인증에는 SHA 인증서 등록이 필수가 아닙니다.
4. 해당 Android 앱의 **google-services.json**을 다운로드합니다. 다음 도구가 필요한 클라이언트 값만 `firebase.local.json`으로 변환합니다.

```powershell
powershell -ExecutionPolicy Bypass -File .\tool\configure_firebase.ps1 -GoogleServicesJson "$env:USERPROFILE\Downloads\google-services.json"
flutter run --dart-define-from-file=firebase.local.json
```

이 앱은 `Firebase.initializeApp(options: ...)`에 값을 직접 전달하므로 Google Services Gradle 플러그인을 추가할 필요가 없습니다. `firebase.example.json`은 필드 형식만 보여주는 빈 예제입니다. Android Studio 실행 구성의 **Additional run args**에도 `--dart-define-from-file=firebase.local.json`을 입력합니다.

`firebase.local.json`과 원본 설정 파일은 Git에서 제외했습니다. 이 값은 Firebase 앱 식별용 클라이언트 설정입니다. 서비스 계정 개인 키·관리자 자격 증명·실제 사용자 비밀번호를 넣지 않습니다. 비밀번호의 검증과 인증 상태 보존은 Firebase SDK에 맡기며 SQLite에는 비밀번호를 저장하지 않습니다.

## Firebase 프로젝트 없이 개발용 인증 시험

Firebase Auth Emulator는 실제 서비스와 분리된 개발용 계정만 사용합니다. Android Studio의 가상 휴대폰과는 별개의 인증 시험 도구입니다.

PC에 Node.js와 Android 실행 환경을 준비한 뒤 터미널을 두 개 엽니다.

```powershell
# 터미널 1: 프로젝트 폴더에서 개발용 인증 서비스 시작
npx --yes firebase-tools emulators:start --only auth --project demo-chaenggyeotshot
```

```powershell
# 터미널 2: Android 가상 기기에서 앱 실행
flutter run --dart-define=USE_AUTH_EMULATOR=true
```

기본 인증 주소는 Android 에뮬레이터에서 PC를 가리키는 `10.0.2.2:9099`입니다. 실제 USB 휴대폰에서는 다음과 같이 연결합니다.

```powershell
adb reverse tcp:9099 tcp:9099
flutter run --dart-define=USE_AUTH_EMULATOR=true --dart-define=AUTH_EMULATOR_HOST=127.0.0.1
```

이 모드는 debug 빌드에서만 허용합니다. 개발용 인증 서비스 재시작 시 계정이 사라질 수 있으므로 실제 계정이나 보존이 필요한 여행 자료를 시험에 사용하지 않습니다. 기본 `firebase.json`은 PC의 로컬 연결만 수신합니다.

## 코드 구성

```text
lib/
  main.dart                         # 시작점
  bootstrap.dart                    # Firebase·SQLite 초기화와 실패 재시도
  app.dart                          # 로그인 상태에 따른 화면 전환
  features/auth/                    # 인증 경계, Firebase 연결, 로그인·회원가입 화면
  features/trips/                   # SQLite 저장소, 계정별 상태, 여행·물품 화면·입력창
test/                               # 실제 SQLite·계정 분리·화면 동작 시험
integration_test/auth_storage_test.dart  # 실제 Android SDK와 개발용 인증 연결 시험
tool/configure_firebase.ps1          # Android Firebase 설정 변환
```

SQLite 파일은 앱 전용 데이터베이스 폴더의 `chaenggyeotshot.db`입니다. 스키마 버전은 4이며 `trips`, `packing_items`, `inspection_records`, `inspection_record_items`를 사용합니다. 준비물의 외래 키와 수량 제약을 유지하고, 모든 조회·등록 시 여행 소유 UID를 확인합니다. 저장 실패나 읽기 실패를 이유로 DB를 삭제하거나 초기화하지 않습니다.

이름은 앞뒤 공백 제거 후 필수입니다. 수량은 기본 1·양의 정수, 메모는 선택이며 줄바꿈을 유지합니다. 동명 여행·준비물도 각기 별도 ID로 등록합니다.

수정·삭제 메뉴는 여행과 준비물 옆의 **⋮**에 있습니다. 여행 삭제는 현재 준비물·출발·복귀 체크도 함께 삭제하며 확인창을 표시합니다. 저장된 점검 기록은 전체 기록에 별도로 남습니다. 이름·수량·메모 수정은 체크 상태를 유지합니다. 체크는 기기 저장 성공 뒤 화면과 진행률에 반영하며, 저장을 일부러 지연시키지 않습니다. 진행률은 수량 합이 아닌 등록 항목 수 기준입니다.

v1 앱의 기존 여행·준비물은 기본 키·소유 UID·이름·수량·메모를 유지하고 출발 체크 열만 기본 미완료로 추가합니다. 앱 제거·데이터 초기화로 업그레이드하지 않습니다.

## 검증

```powershell
dart format lib test integration_test
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --dart-define=USE_AUTH_EMULATOR=true
```

개발용 인증 서비스를 켠 상태에서 Android 통합 시험은 별도로 실행합니다.

```powershell
flutter test integration_test/auth_storage_test.dart --no-uninstall --device-id=<Android기기ID>
```

2026-10-29 확인: SQLite 파일 재연결 보존·소유자 분리·타 여행 접근 차단·입력 검증·동명 항목, 이전 세션의 늦은 결과 차단, 회원가입·로그인 오류·등록·취소·저장 실패·계정 변경 화면 테스트 **15개 통과**, Android debug APK 빌드 성공. 위젯 시험의 인증 경계는 모의 인증이며 실제 Firebase 클라우드 가입 시험을 뜻하지 않습니다. Pixel_9_Pro Android 가상 기기에서 실제 Firebase SDK + Auth Emulator로 회원가입·로그아웃·재로그인, 네이티브 SQLite 재연결 보존·계정 분리 통합 시험 1개도 통과했습니다. 이후 실제 Firebase 설정으로 Android 앱을 실행했고, 사용자가 회원가입 후 준비물 수동 등록까지 정상 동작한다고 확인했습니다. 이는 사용자 확인 결과이며 자동화된 클라우드 계정 시험을 추가 수행했다는 뜻은 아닙니다.

Codex 환경에서는 Flutter 실행기의 SDK Git 조회 제한 때문에 설치된 Flutter 도구를 직접 호출하는 임시 래퍼를 사용했습니다. `work/`는 캐시·로그·중간 산출물이며 Git·정적 분석에서 제외합니다. SDK 원본은 수정하지 않았습니다.

## 다음 개발

다음 설계 문서: [사진 촬영·선택·미리보기·교체·취소 설계안](docs/superpowers/specs/2026-10-30-photo-input-design.md). 확정 사진을 기기에 보관해 재실행 후 유지하는 정책은 사용자 확정입니다. 사용 확정 전 후보·교체 취소/실패·복구·사진 파일 관리·기존 기록 보존과 새 패키지/DB 구조는 검토용 제안입니다. 이번에는 문서만 작성했으며 앱은 SQLite v4·사진 미구현 상태를 유지합니다.

사용자가 승인한 [점검 기록 설계안](docs/superpowers/specs/2026-10-29-inspection-records-design.md)과 [구현 계획](docs/superpowers/plans/2026-10-29-inspection-records.md)에 따라 기록 기능을 구현했습니다. 상세 결과는 [검증 보고](docs/INSPECTION_RECORD_STATUS.md)를 참조하세요.

복귀 기능은 [승인된 설계](docs/superpowers/specs/2026-10-29-return-checklist-design.md)대로 구현했습니다. 여행을 열고 **복귀**를 누릅니다. **복귀 대상 관리**에서 제외·재포함하고 **복귀 준비물 추가**로 구입품을 등록합니다. 제외한 항목도 관리창의 ⋮에서 수정·삭제할 수 있습니다.

복귀 체크는 최초 미완료이며 재진입·재실행·대상 제외/재포함 후에도 유지됩니다. 복귀 전용은 출발 목록·진행률에서 빠집니다. v2의 기존 출발 체크는 유지하며 복귀 정보 열만 추가합니다. 단계·필터 전환은 체크를 초기화하지 않습니다.

검토용 문서: [여행·준비물 수정/삭제와 출발 체크리스트 설계안](docs/superpowers/specs/2026-10-29-departure-checklist-design.md). 기존 SQLite 자료를 보존하는 확장, 진행률·미완료 필터·자동 저장 및 실패 처리를 정리했습니다. 사용자 승인한 이름·수량·메모 수정 시 체크 유지와 저장 성공 후 화면 반영 정책으로 구현했습니다.

다음은 사진 입력·AI 분석과 분석 결과의 기록 확장을 설계합니다. 기존 BR·AC와 미결정 사항을 먼저 확인하며, 현재 수동 기록 구현을 사진·AI 완료로 표시하지 않습니다.


### 출발 체크리스트 추가 검증

저장소·컨트롤러·화면 시험 37개와 Android 네이티브 저장소·화면 통합 시험 2개를 통과했습니다. Android 통합 시험은 실제 사용자 DB와 별도 파일을 사용합니다. 실행 도구의 자동 앱 제거를 막기 위해 반드시 다음 옵션을 사용합니다.

```powershell
flutter test integration_test/checklist_storage_test.dart --no-uninstall --device-id=<Android기기ID>
```

시험 앱 실행 후에는 실제 Firebase 설정을 사용하는 main 앱을 다시 실행합니다. 가상 기기에서 체크 저장 20회는 13.29~22.73ms, 중앙값 15.74ms였으며 기기·디스크 상태에 따른 지연을 보장하는 수치는 아닙니다. 세부 결과와 기존 DB 보존 확인은 docs/DEPARTURE_CHECKLIST_STATUS.md를 참조합니다.

### 복귀 점검 검증

단위·위젯 시험 51개 통과. Android 시험은 별도 DB와 앱 제거 방지 옵션으로 실행합니다. 기존 자료 보존·Android 결과는 [복귀 검증 보고](docs/RETURN_CHECKLIST_STATUS.md)를 참조합니다.

```powershell
flutter test integration_test/return_checklist_test.dart --no-uninstall --device-id=<Android기기ID>
```

### 복귀 전용 수정창 보완

복귀 전용 안내문과 이름 입력창 라벨의 겹침을 수정했습니다. 기본·확대 글자 크기 회귀 시험 포함 전체 53개, Android 통합 2개를 통과했습니다. 실제 앱을 데이터 유지 업데이트했고 기존 여행·준비물·두 체크 전후 값이 일치했습니다. [검증 기록](docs/RETURN_EDITOR_UI_FIX.md)을 참조하세요.

2026-10-30 전체 기록 설계 구현을 승인받아 아래 기능을 추가했습니다.

### 점검 기록 사용·최신 검증 (2026-10-30)

1. 여행을 열고 출발 또는 복귀에서 **기록 저장**을 누릅니다. 미완료가 남아 있어도 **이 상태로 저장**할 수 있습니다. 대상이0개면 준비물/복귀 대상을 먼저 추가합니다.
2. 저장 안내의 **기록 보기**, 여행 상세 상단 시계 아이콘 **이 여행 기록**, 나의 여행 상단 시계 아이콘 **점검 기록**에서 조회합니다. 전체/출발/복귀 필터와 추가 읽기가 가능합니다.
3. 기록 상세는 저장 당시 상태를 읽기 전용으로 보여줍니다. 현재 준비물을 수정하거나 여행을 삭제해도 그대로 남습니다.
4. 기록의 ⋮ → **기록 삭제**로 그 기록만 삭제합니다. 현재 여행·준비물·두 체크·다른 기록은 유지합니다.

명시적으로 다시 저장하면 새 시점 기록이 추가되며, 같은 저장창의 재시도·연속 탭은 한 건으로 처리합니다. 기록 저장/삭제가 체크를 초기화하지 않습니다. v3→v4는 기록 테이블·인덱스만 추가하고 기존 데이터는 유지합니다. 과거 기록을 임의 생성하지 않습니다.

전체 시험74개, Android 기록 통합2개, 정적 분석·일반 debug APK 빌드/데이터 유지 업데이트를 통과했습니다. 실제 사용자 DB의 전체 원본 값과 두 체크·대상/전용 플래그도 전후 일치했습니다. [검증 보고서](docs/INSPECTION_RECORD_STATUS.md)를 확인하세요.

```powershell
flutter test integration_test/inspection_record_test.dart --no-pub --no-uninstall --device-id=<Android기기ID>
```
