# Firebase AI Logic 연결 설정

2026-11-08 갱신 · PROJECT_CONTEXT1.37 / AGENTS.md · Firebase AI Logic / 자유 품목 schema3 / SQLite v10

앱 구현과 Firebase 콘솔의 실제 설정·서비스 검증을 구분한다. **현재 사진 품질 시험과 추가 AI 호출은 보류 중**이다. 아래는 설정 확인·향후 사용 안내이며 이번 문서 정리에서 콘솔/결제/인증 설정을 변경하거나 앱 설치·사진 전송·AI 요청을 수행하지 않는다.

변경사항:
- 고정6종·사진1장 안내를 자유 품목·단계별1~3장·요청당최대20후보/20대상으로 정리했다.
- 1024px 기본 파생 PNG·독립 사진/AI 기록·최신 분석 단계 표시를 반영했다.
- 데이터가 있는 기기는 빌드와 직접 `adb install -r --user`를 구분하고 설치 실패 시 중단하도록 안내했다.
- 이전 버전·시험 수치는 마지막 변경 이력과 기존 보고서에 보존했다.

제안: 새 서비스·패키지·콘솔 설정 변경은 없다. 실제 프로젝트 보안/모니터링 상태는 별도 확인이 필요하다.

## 1. 같은 Firebase 프로젝트 확인

기존 프로젝트 **chaenggyeotshot**, Android 앱 **com.example.chaenggyeotshot**을 사용한다. Firebase Authentication 이메일/비밀번호 계정과 기존 firebase.local.json은 그대로 둔다. 새로운 Firebase 프로젝트나 서비스를 만들기 위해 앱을 제거·초기화하지 않는다.

Firebase Authentication은 로그인, AI Logic은 Gemini 연결, App Check는 앱/기기 확인을 담당한다. 기기 SQLite의 여행 소유권·계정별 결과 분리는 앱이 검사한다.

### 기존 클라이언트 설정 유지

현재 `lib/bootstrap.dart`는 프로젝트 루트의 Git 제외 `firebase.local.json`을 `--dart-define-from-file`로 읽고 다음 네 값으로 `Firebase.initializeApp(options: ...)`를 호출한다. `firebase.example.json`은 빈 형식 예제다.

| 필드 | 의미 |
|---|---|
| `FIREBASE_API_KEY` | Firebase Android 앱 식별용 클라이언트 API 키 |
| `FIREBASE_APP_ID` | 등록된 Firebase Android 앱 ID |
| `FIREBASE_MESSAGING_SENDER_ID` | Firebase 프로젝트의 메시징 발신자 ID |
| `FIREBASE_PROJECT_ID` | 기존 Firebase 프로젝트 ID |

이미 연결된 프로젝트에서 새 프로젝트 생성·설정 재생성·Google Services Gradle 플러그인 추가는 필요 없다. `google-services.json` 파일을 놓기만 하면 이 Dart 실행 설정이 자동으로 채워지는 구조도 아니다. 기존 `firebase.local.json`·Android 설정을 유지한다. 서비스 계정 JSON/개인 키·Firebase Admin 자격 증명·Gemini 비밀 키·사용자 비밀번호를 여기에 넣지 않는다.

## 2. Firebase AI Logic 준비

1. [Firebase 콘솔](https://console.firebase.google.com/)에서 기존 프로젝트를 선택한다.
2. **AI Services → AI Logic → Get started**로 이동한다. 콘솔 언어에 따라 메뉴 이름은 다를 수 있다.
3. 설계의 시작 구성인 **Gemini Developer API**를 선택하고 안내에 따라 필요한 API를 활성화한다. Agent Platform Gemini API로 자동 전환하지 않는다.
4. 프로젝트/모델의 이용 자격·할당량·무료/유료 조건을 확인한다. 결제 연결·선불 충전·Blaze 전환은 본인이 조건을 확인한 뒤 결정한다. AI Studio에서 사진 인식이 됐다는 사실만으로 이 프로젝트의 앱 호출까지 준비됐다고 판단하지 않는다.
5. Gemini 비밀 키는 관리형 서비스에서 보호한다. PC의 GEMINI_API_KEY를 Flutter 소스·리소스·Dart define·firebase.local.json에 넣지 않는다. 기존 Firebase 앱 식별용 클라이언트 API 키와 구분한다.

현재 기본 모델은 사용자 확정 **gemini-3.5-flash-lite / MINIMAL**이다. 새 요청은 `packing-open-v3`·schema3이며 품목 종류의 고정 목록은 없다. 출발은 최대20후보를 찾고 복귀는 같은 여행의 선택한 최대20항목과 대조한다. 수동 목록 총개수 제한이 아니다. 구형6종/schema1·2 결과는 호환 읽기로 유지하며 새 요청 제한으로 해석하지 않는다. 현재 앱에 제공자/모델 자동 fallback·온디바이스·Cloud Storage 업로드·여행 동기화는 없다.

근거: [Flutter 시작 안내](https://firebase.google.com/docs/ai-logic/get-started?platform=flutter), [지원 모델](https://firebase.google.com/docs/ai-logic/models), [이용 비용/조건](https://firebase.google.com/docs/ai-logic/pricing).

## 3. 로그인한 사용자로 제한

**AI Services → AI Logic → Settings → Authenticated-users mode**에서 강제 적용 상태를 확인한다. 이는 프로젝트 단위 설정으로 다른 AI Logic 클라이언트에도 영향을 주므로 확인과 설정 변경을 구분한다. 이번 작업에서 설정을 바꾸거나 강제 적용 완료로 판정하지 않았다. SDK `firebase_ai`5.1.0은 같은 FirebaseApp의 FirebaseAuth를 사용하며 앱도 호출 전후 UID와 요청 세대를 확인한다.

이 설정만으로 앱/기기 확인이 되는 것은 아니다. 다음 App Check도 함께 적용한다. 다른 UID의 기기 DB 소유권을 Google이 검증하는 구조는 아니다.

근거: [인증 사용자 모드](https://firebase.google.com/docs/ai-logic/auth-mode).

## 4. Android App Check

1. 콘솔의 **Security → App Check → APIs → Firebase AI Logic**에서 강제 적용 상태를 확인한다. 공식 안내는2026-11-02부터 자동 강제 적용을 진행한다고 설명한다. 실제 프로젝트의 적용 상태는 별도로 확인해야 하며, 보안을 끄는 방법으로 오류를 우회하지 않는다.
2. **Apps**에서 기존 Android 앱 등록과 개발 토큰 관리 위치를 확인한다.
3. **개발/debug:** 앱은 `AndroidDebugProvider`를 사용한다. `FirebaseAnalysisGateway.forApp`은 실제 요청 시 제공자를 활성화하므로 단순 앱 실행만으로 토큰 로그가 생긴다고 보장하지 않는다. 기존 등록 토큰 상태만 확인하고, 현재 보류 중에는 토큰 발급을 위해 분석 버튼을 누르지 않는다. 향후 실제 연동을 재개할 때 필요한 토큰은 Logcat의 `DebugAppCheckProvider`/`Firebase App Check debug token`으로 찾고 해당 앱의 **Manage debug tokens**에 본인만 등록한다. 값은 소스·문서·공유 로그에 넣지 않는다.
4. **release:** 코드의 제공자는 `AndroidPlayIntegrityProvider`다. 현재 Android release 서명 설정은 아직 debug 키를 사용하므로 이 프로젝트의 debug/release APK를 검증된 배포본으로 설명하지 않는다. 실제 배포 서명·Play Integrity 등록·실물 검증은 남은 작업이며 이번 문서 정리에서 변경하지 않는다.

유효한 인증/App Check 상태가 없으면 요청이 거절될 수 있다. 앱은 생성 요청을 자동 반복하지 않는다. Auth Emulator 실행에서는 AI 활성 플래그와 관계없이 실제 AI gateway를 사용하지 않는다. 제공자 활성화 로그는 유효한 토큰 취득·콘솔 강제 적용·AI 응답 성공의 증거가 아니다.

근거: [App Check 설정](https://firebase.google.com/docs/ai-logic/app-check).

## 5. 사진/프롬프트 모니터링·이용 조건

추후 실제 사진 전송을 재개하기 전에 **AI Services → AI Logic → Settings → AI monitoring**을 확인한다. 초기 구성에서는 본문 수집을 사용하지 않는 정책을 유지한다. 이미 모니터링을 켰다면 공식 안내의 프롬프트/응답 저장 제외 방법과 Cloud Logging 보존/접근을 확인한다. 앱의 안전한 진단 로그와 클라우드 본문 수집은 별개이며, 관리형 프록시 사용을 무보관 또는 학습 미사용으로 설명하지 않는다. 이번에 모니터링을 켜거나 설정을 바꾸지 않았다.

무료/유료 및 선택 제공자에 따른 데이터 이용 조건 확인은 남아 있다. 앱은 사진 입력 전 개인정보/밝기·겹침 안내와 외부 전송 전 확인·취소를 제공한다. 새 요청에는 현재 단계의 확정 사진 **1~3장의 분석용 파생 PNG**를 한 번에 보낸다. 출발 발견은 기존 준비물 목록을 보내지 않으며, 목록 대조는 사용자가 확인한 대조 이름/선택 외형 힌트와 임시 키를 보낸다. 개인 메모·희망 수량·직접 체크·기기 여행/물품 ID·UID는 프롬프트에 넣지 않는다. 사용자가 대조 이름/힌트에 입력한 내용은 전송 대상이므로 실제 전송 내용 확인이 필요하다. SDK 인증/서비스 메타데이터는 별개다.

사용자별 분당 한도와 제공자의 프로젝트/모델 할당량을 확인한다. 클라이언트 제한이나 비용 알림을 계정별 영속 일일 한도·결제 상한으로 취급하지 않는다.

근거: [모니터링의 본문 저장](https://firebase.google.com/docs/ai-logic/monitoring), [공식 할당량](https://firebase.google.com/docs/ai-logic/quotas), [Gemini 데이터 이용 조건](https://ai.google.dev/gemini-api/terms).

## 6. 빌드 설정과 자료를 보존하는 업데이트 경로

### 현재 빌드 설정

아래 표는 기존 코드의 동작이다. 현재 실행 중인 APK의 값은 빌드 기록으로 확인해야 하며 파일 이름이나 분석 버튼 표시만으로 판단하지 않는다.

| 설정 | 현재 동작 |
|---|---|
| `--dart-define-from-file=firebase.local.json` | 기존 실제 Firebase 클라이언트 설정을 전달 |
| `ENABLE_FIREBASE_AI=false` 또는 생략 | 실제 AI gateway 대신 비활성 안내, 사진 보관/수동 체크/기록은 유지 |
| `ENABLE_FIREBASE_AI=true` | 실제 AI gateway 사용 가능. 사진 확정이나 앱 실행만으로 자동 생성하지 않고 사용자 요청/전송 확인이 필요 |
| `USE_AUTH_EMULATOR=true` | 개발용 인증, 실제 AI gateway 비활성. 실제 클라우드 계정과 구분 |
| 모델/해상도 | Flash-Lite/MINIMAL·PNG 긴 변 최대1024px가 기본. 추가 선택 옵션 없음 |

옛 `FIREBASE_AI_FLASH_LITE_TRIAL` 옵션은 제거된 분기이며 현재 모델을 바꾸지 않는다. 실제 AI 활성 옵션과 모델/해상도 기본값을 혼동하지 않는다. 작은 사진은 확대하지 않고 원본·미리보기2048px/카드512px는 유지한다. 기존 한 장4MiB/총12MiB·출력6144·근거120자·요청40초는 그대로다.

현재 보류 상태의 향후 점검용 일반 앱 빌드 예시는 다음과 같다. **빌드는 설치·실제 분석을 실행하지 않는다. 이번 문서 정리에서는 이 명령도 실행하지 않았다.**

```powershell
flutter build apk --debug --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=false --dart-define=USE_AUTH_EMULATOR=false
```

추후 실제 AI 사용을 재개하기로 한 경우에만 기존 AI 활성 값을 `true`로 빌드한다. Android Studio의 **Run → Edit Configurations → main.dart → Additional run args**도 같은 설정을 받지만, 아래 자료 보존이 필요한 설치/업데이트 경로를 대신하지 않는다. 기존 사용자의 계정·사진·DB를 시험용으로 바꾸지 않는다.

### 데이터가 있는 기기 업데이트

`flutter run`/`flutter install`과 Android 자동 시험은 설치 실패 시 기존 앱을 제거하고 재설치할 수 있다. **시험 종료의 `--no-uninstall`만으로 시작 중 제거를 막는 것은 아니다.** 현재 프로젝트에서는 빌드와 설치를 분리한다. [실물 통합 점검 v0.2](superpowers/specs/2026-11-02-physical-android-no-ai-test-plan.md)의 준비·보존·서명 확인을 먼저 따른다.

1. 실행 대상 기기·Android 사용자/프로필·패키지와 APK/기존 앱의 서명 호환을 확인한다. Firebase UID와 Android 사용자 ID는 다르다.
2. 기존 자료가 있으면 승인된 범위의 보존본과 해시를 확인한다. 공개 폴더/Git에 DB·사진·인증 자료를 넣지 않는다.
3. 검증한 일반 APK를 **직접 `adb -s <확인한 기기 ID> install -r --user <확인한 Android 사용자 ID> <확인한 APK 경로>`**로 업데이트한다. 꺾쇠 값은 설명용이며 그대로 실행하지 않는다. 실패/시간 초과면 즉시 중단하고 앱 제거·데이터 초기화·다른 설치 도구로 자동 재시도하지 않는다.
4. 설치 성공 뒤 확인한 패키지를 실행하고 자료/사진 해시·저장 값·실행 오류를 비교한다. 현재 보류 중에는 분석/전송 확인 버튼을 누르지 않는다.

현재 에뮬레이터용 최신 APK는1024px·AI 활성으로 빌드됐지만 이는 새 분석 승인이나 휴대폰 배포본을 뜻하지 않는다. 정확한 파일/해시·보존 결과는 [기본값 적용 보고](ANALYSIS_1024_DEFAULT_STATUS.md)를 확인한다. 실물 폰용 APK·서명·사용자 범위는 별도로 확인한다.

## 7. 현재 앱의 출발·복귀·기록 흐름

아래는 구현된 기능 설명이며 **현재 보류 중에 실제 AI 시험을 실행하라는 지시가 아니다.**

### 출발에서 목록 만들기

1. 여행에서 사진1~3장 촬영/선택 → 원본 비율 미리보기·확대·순서/교체/제거 검토 → **사진 묶음 사용**으로 전체를 명시적 확정한다. 취소/실패는 이전 확정 사진을 유지한다. 구형 단일 사진도 호환 조회한다.
2. 향후 분석 재개 시 **사진에서 준비물 찾기** → 외부 전송 확인 → **분석 시작**을 사용한다. 사전 준비물·종류 등록 없이 자유 이름의 후보 최대20개를 한 요청으로 받는다.
3. 후보의 화살표로 상세를 펼쳐 이름·수량·메모·중복을 확인하고 **선택 N개 추가**로 일괄 저장한다. 수량 기본1은 AI 계수가 아니며 사용자가 확인한다. 같은 이름/유사 항목은 기본 제외하고 별도 추가 동의가 필요하다. 사진 간 수량을 자동 합산하거나 기존 항목을 병합하지 않는다.
4. 이름은 후보 검토 후 일괄 추가할 때 함께 확정한다. 새 항목의 두 직접 체크는 미완료이며 실제 수납 뒤 사용자가 출발 체크한다. 사진 밖/누락 물품은 기존 **준비물 추가**로 수동 등록한다.

상단 **사진으로 목록 만들기**는 사진 영역으로 이동만 한다. 기존 수동 목록의 대조는 기본 접힌 **기존 목록과 사진 대조(선택)**에서 사용할 수 있다. 사진을 넣거나 영역으로 이동한 것만으로 분석·체크를 시작하지 않는다.

### 복귀에서 같은 목록 대조

1. 같은 여행의 복귀 대상을 확인하고 사진1~3장을 확정한다. 복귀 제외·재포함은 기존 두 체크를 보존하고 여행 중 구입품은 복귀 전용으로 추가한다.
2. 향후 **복귀 사진 분석**에서 이번에 대조할 최대20항목을 고른다. 수동 항목도 **사진 대조 정보**의 대조 이름/선택 힌트를 확인해 포함할 수 있다. 이름 확인은 인라인 명시적 저장이며 기존 종류 선택 방식으로 안내하지 않는다.
3. 실제 전송 이름/힌트 확인 뒤 사진과 목록을 한 번에 대조한다. 원래 AI 판정·사용자 수정·원래 값 복원은 직접 완료 체크와 독립적이다.
4. 성공 후 **복귀 체크리스트 확인** 창은 기존 복귀 체크를 초기값으로 연다. AI 판정으로 자동 선택하지 않고, 사용자가 바꾼 값만 **복귀 체크 저장**으로 한 번에 저장한다. **체크리스트 한 번에 확인**으로 수동 점검도 가능하다.

같은 사진 재분석 실패/취소는 이전 유효 판정/수정/후보를 유지하고, 새 사진은 해당 단계의 이전 판정만 미적용이다. 새 사진/재분석이 기존 등록 항목·두 체크·기록을 지우지 않는다. 응답의 로컬 저장만 실패한 재시도는 SDK 호출 없이 저장한다. 취소/40초 종료는 공급자 처리/과금 취소를 보장하지 않는다.

사진 생략/AI 실패 후에도 수동 등록·체크·사진 보관·기록 저장을 사용할 수 있다. 다만 DB 오류로 저장 보호 상태이면 성공으로 표시하지 않고 검사/명시적 재개 경로를 사용한다. DB 초기화·자동 복원·앱 제거로 해결하지 않는다.

### 사진·AI를 담은 점검 기록

현재 기록은 사진0~3장의 **기록별 독립 복사본**과 당시 원래 AI/사용자 수정/직접 체크를 구분해 저장·조회한다. 자유 품목은 기록format3, 과거format0~2는 호환 읽기한다. 과거 기록에 현재 사진/AI를 소급하지 않는다. 여행 삭제·현재 사진 교체 후에도 기록은 남고, 기록 삭제는 현재 여행/사진/두 체크를 바꾸지 않는다.

관련 구현/검증은 [자유 품목](OPEN_ITEM_RECOGNITION_STATUS.md), [다중 사진](MULTI_PHOTO_STATUS.md), [독립 사진/AI 기록](RECORD_EVIDENCE_STATUS.md), [오류·복구](STORAGE_RECOVERY_STATUS.md), [최신 UI](UI_UX_REFINEMENT_STATUS.md)를 따른다.

## 8. 시간 초과 진단

2026-11-08 보강한 debug `AI_DIAG`는 허용된 단계명·시간·응답 메타데이터/오류 분류만 출력한다. UID·키/토큰·비밀번호·사진·물품명·프롬프트/응답 본문·오류 원문은 출력하지 않는다. Android/Firebase SDK 자체의 개발 토큰 로그는 별도이므로 전체 Logcat을 그대로 공유/커밋하지 않는다. 현재 보류 중에는 진단을 위해 새 분석을 누르지 않는다.

Logcat에서 Pixel 기기를 선택한 뒤 다음으로 검색한다.

```text
package:com.example.chaenggyeotshot AI_DIAG
```

- coordinator image_prepare_begin/end: 로컬 사진 검사/전송 파생본 준비.
- gateway app_check_activate_begin/end: App Check 제공자 활성화. end가 있어도 유효한 토큰 발급까지 증명하지는 않는다.
- gateway sdk_generate_begin/end: SDK generateContent 진입/반환. 이 구간에는 SDK 내부의 App Check/사용자 인증 토큰 준비·네트워크 전송·모델 응답 대기가 포함된다. begin만 보고 실제 사진 업로드나 서버 수신 완료로 단정하지 않는다.
- response / terminal_error: 응답 개수·종료 사유·차단 여부·토큰 수 또는 허용 목록의 실패 분류. `candidates`는 응답 후보 개수이며 준비물 개수가 아니다. 미제공 토큰 수(-1)는0으로 해석하지 않는다.
- open_validation passed/rejected: 앱의 schema3/사진 슬롯·요청 대상 형식 검사. 통과가 실제 물품 정확도나 저장 성공을 뜻하지 않는다.
- coordinator app_wait_timeout: 앱의40초 대기가 끝남. Google 요청 취소·과금 취소를 뜻하지 않는다. 이후 SDK end가 늦게 나올 수 있고 그 결과를 다른 사진/계정에 적용하지 않는다.

화면은 실제 **사진 준비 → AI 분석 → 결과 저장**을 구분한다. 하늘색 왕복 스캔/흰 반투명 막은 해당 사진의 AI 응답 대기에서만 표시하며 선 위치·왕복 횟수는 완료율이 아니다. 완료율 API가 없어 가짜 퍼센트·남은 시간을 만들지 않는다. 움직임 감소에서는 정적으로 표현한다.

시간 초과만 보고 모델을 바꾸거나 대기 시간을 늘리지 않는다. 먼저 디버그 토큰 등록/재실행·에뮬레이터 부팅/인터넷·각 단계 로그를 대조한다. 재시험은 사용자가 한 번 요청하며 자동으로 반복하지 않는다. 토큰이 나온 전체 로그나 사진/응답을 채팅·소스에 복사하지 않는다.


## 9. 유지한 변경 이력과 미검증 범위

| 시점 | 당시 내용 / 현재와 구분 |
|---|---|
| 2026-10-30 | Firebase AI Logic 연결·고정6종/단일 사진·당시 수동 기록 안내 도입. 원본 설명은 Git 이력과 [AI 구현 보고](AI_ANALYSIS_STATUS.md)에 보존 |
| 2026-10-31 | 승인 합성1회43.745초, 당시3.8Flash/low·40초 유지. 이후 사용자 비교/승인으로 Flash-Lite/MINIMAL 기본값 전환. [모델 비교](FLASH_LITE_TRIAL_STATUS.md) |
| 2026-11-01~02 | 다중 사진·독립 사진/AI 기록·자유 품목/v10 도입. 위 고정6종·수동 기록만이라는 안내를 현재 요구로 사용하지 않음 |
| 2026-11-08 | 기존3장/1536·1024px 각3회 비교 뒤1024px 기본값 승인. [비교/한계](OPEN_RESOLUTION_1024_TRIAL_STATUS.md), [적용/검증](ANALYSIS_1024_DEFAULT_STATUS.md). 이번 문서 정리의 추가 AI 호출0회 |

콘솔 강제/차단·release 서명/Play Integrity·제공자 이용/보관 조건·다양한 사진 품질/장기 속도·실물 최신 전체 흐름은 별도 확인 사항이다. 앞선 작은 표본이나 SDK 형식 검사 통과를 일반 품질 합격으로 확대하지 않는다. 이번 작업은 문서·변경 파일/비밀 정보 검토·로컬 Git 커밋이며 설정 변경·사진 품질 시험·추가 AI 호출은 하지 않는다.
