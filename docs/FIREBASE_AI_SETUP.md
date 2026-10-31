# Firebase AI Logic 연결 설정

2026-10-30. 앱의 분석 코드와 Firebase 콘솔 설정은 별개다. 기존 Authentication·SQLite·사진·수동 기록을 유지한다. 이 문서를 작성하면서 콘솔·결제·보안 설정을 변경하거나 실제 사진을 전송하지 않았다.

## 1. 같은 Firebase 프로젝트 확인

기존 프로젝트 **chaenggyeotshot**, Android 앱 **com.example.chaenggyeotshot**을 사용한다. Firebase Authentication 이메일/비밀번호 계정과 기존 firebase.local.json은 그대로 둔다. 새로운 Firebase 프로젝트나 서비스를 만들기 위해 앱을 제거·초기화하지 않는다.

Firebase Authentication은 로그인, AI Logic은 Gemini 연결, App Check는 앱/기기 확인을 담당한다. 기기 SQLite의 여행 소유권·계정별 결과 분리는 앱이 검사한다.

## 2. Firebase AI Logic 준비

1. [Firebase 콘솔](https://console.firebase.google.com/)에서 기존 프로젝트를 선택한다.
2. **AI Services → AI Logic → Get started**로 이동한다. 콘솔 언어에 따라 메뉴 이름은 다를 수 있다.
3. 설계의 시작 구성인 **Gemini Developer API**를 선택하고 안내에 따라 필요한 API를 활성화한다. Agent Platform Gemini API로 자동 전환하지 않는다.
4. 프로젝트/모델의 이용 자격·할당량·무료/유료 조건을 확인한다. 결제 연결·선불 충전·Blaze 전환은 본인이 조건을 확인한 뒤 결정한다. AI Studio에서 사진 인식이 됐다는 사실만으로 이 프로젝트의 앱 호출까지 준비됐다고 판단하지 않는다.
5. Gemini 비밀 키는 관리형 서비스에서 보호한다. PC의 GEMINI_API_KEY를 Flutter 소스·리소스·Dart define·firebase.local.json에 넣지 않는다. 기존 Firebase 앱 식별용 클라이언트 API 키와 구분한다.

현재 기본 모델은 사용자 확정 **gemini-3.5-flash-lite / MINIMAL**이다. 후보 목록은 trial-v1이며 여섯 물품의 최종 인식 합격을 뜻하지 않는다. 현재 앱은 제공자/모델 자동 fallback·온디바이스·Cloud Storage 업로드·여행 동기화를 하지 않는다.

근거: [Flutter 시작 안내](https://firebase.google.com/docs/ai-logic/get-started?platform=flutter), [지원 모델](https://firebase.google.com/docs/ai-logic/models), [이용 비용/조건](https://firebase.google.com/docs/ai-logic/pricing).

## 3. 로그인한 사용자로 제한

**AI Logic → Settings → Authenticated-users mode**에서 강제 적용을 확인한다. 기존 프로젝트의 모든 AI Logic 앱에 영향을 주므로 다른 클라이언트가 있다면 함께 확인한다. SDK 5.1.0은 같은 FirebaseApp의 FirebaseAuth를 사용하며 앱도 호출 전후 UID를 확인한다.

이 설정만으로 앱/기기 확인이 되는 것은 아니다. 다음 App Check도 함께 적용한다. 다른 UID의 기기 DB 소유권을 Google이 검증하는 구조는 아니다.

근거: [인증 사용자 모드](https://firebase.google.com/docs/ai-logic/auth-mode).

## 4. Android App Check

1. 콘솔의 **Security → App Check → APIs**에서 Firebase AI Logic의 강제 적용 여부를 확인한다. 보안을 끄는 방법으로 오류를 우회하지 않는다.
2. 현재 Android 앱을 App Check에 등록한다.
3. **개발/debug 실행:** 앱은 AndroidDebugProvider를 사용한다. AI 기능을 켜고 처음 요청하면 Android Studio Logcat의 DebugAppCheckProvider에서 개발 토큰을 확인할 수 있다. 그 토큰을 해당 앱의 **Manage debug tokens**에 본인만 등록한다. 채팅·스크린샷·공유 로그·소스·커밋에 토큰을 넣지 않는다.
4. **release 배포:** 앱은 AndroidPlayIntegrityProvider를 사용한다. 실제 앱 서명·배포 방식에 맞게 Play Integrity를 등록하고 실물 기기에서 확인한다. 개발 토큰/debug 앱을 배포하지 않는다.

개발 토큰 등록 전 첫 요청은 거절될 수 있다. 등록 후 앱을 재실행하고 사용자가 다시 요청한다. 앱은 자동으로 생성 요청을 반복하지 않는다. Auth Emulator 실행에서는 실제 AI 연결이 꺼지고 시험에서는 가짜 외부 경계를 사용한다.

근거: [App Check 설정](https://firebase.google.com/docs/ai-logic/app-check).

## 5. 사진/프롬프트 모니터링·이용 조건

첫 실제 사진 전송 전에 **AI Logic → Settings/AI monitoring**을 확인한다. 초기 구성에서는 본문 수집을 사용하지 않는다. 이미 모니터링을 켰다면 공식 안내의 프롬프트/응답 저장 제외 방법과 Cloud Logging 보존/접근을 확인한다. 관리형 프록시 사용을 무보관 또는 학습 미사용으로 설명하지 않는다.

무료/유료 및 선택 제공자에 따른 데이터 이용 조건을 확인하고 개인정보 없는 시험 사진으로 시작한다. 앱은 사진 전송 전 안내와 취소를 제공하며 얼굴·여권·객실 번호를 제외하도록 안내한다. 현재 단계의 확정 사진 파생본1장과 표준 종류만 모델 입력에 넣으며 개인 메모·수량·직접 체크·기기 여행/물품 ID는 넣지 않는다. SDK 인증/서비스 메타데이터는 별개다.

사용자별 분당 한도와 제공자의 프로젝트/모델 할당량을 확인한다. 클라이언트 제한이나 비용 알림을 계정별 영속 일일 한도·결제 상한으로 취급하지 않는다.

근거: [모니터링의 본문 저장](https://firebase.google.com/docs/ai-logic/monitoring), [공식 할당량](https://firebase.google.com/docs/ai-logic/quotas), [Gemini 데이터 이용 조건](https://ai.google.dev/gemini-api/terms).

## 6. 앱 실행

기본 실행은 AI 연결 안내만 제공한다. 위 프로젝트 설정을 확인한 뒤 아래 옵션으로 켠다. 네이티브 패키지가 추가됐으므로 실행을 완전히 종료한 뒤 다시 시작한다. **앱을 제거하거나 데이터를 지우지 않는다.**

```powershell
flutter pub get
flutter run -d emulator-5554 --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true
```

실제 기기는 flutter devices의 해당 ID로 바꾼다. Android Studio의 **Additional run args**에도 다음을 넣을 수 있다.

```text
--dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true
```

이 옵션은 콘솔 설정을 대신하지 않는다. 키/계정/결제/보안 설정을 자동 변경하지 않고, 기본 실행에서 외부 요청을 막기 위한 로컬 사용 설정이다.

### Flash-Lite 기본 실행

2026-10-31 사용자가 비교 후 `gemini-3.5-flash-lite`/MINIMAL을 기본 모델로 확정했다. **추가 모델 선택 옵션은 필요 없다.** 기존 Firebase 연결 설정과 AI 활성화 옵션은 유지한다.

```powershell
flutter run -d emulator-5554 --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true
```

Android Studio의 **Run → Edit Configurations → main.dart → Additional run args**에는 기존 `--dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true`를 유지한다. 이전에 추가한 `--dart-define=FIREBASE_AI_FLASH_LITE_TRIAL=true`는 지워도 된다. 이 옛 옵션이 남아 있거나 false여도 현재 모델을 바꾸지 않는다. 코드를 반영하려면 실행 중인 앱을 중지한 뒤 다시 실행한다. 앱 제거·데이터 초기화는 필요 없다.

모델명과 MINIMAL은 앱 코드에서 함께 고정하며 자동 fallback은 없다. 과거 분석 행의 모델명·원래 판정·수정값은 유지하고 새 요청부터 Lite로 저장한다. 앱40초·PNG·프롬프트·출력 상한·엄격 검증·직접 체크 분리 정책은 그대로다. 기존 비교 수치와 기본값 전환 검증은 [Flash-Lite 보고](FLASH_LITE_TRIAL_STATUS.md)를 따른다. 기본 모델 선택을 최종 지원 품목/일반 정확도 합격으로 확대하지 않는다.

## 7. 출발 사진 생성·복귀 대조 시험

### 출발에서 목록 만들기

1. 여행을 열고 출발 사진 촬영/선택 → 미리보기 → **이 사진 사용**. 준비물0개/분석 종류 미지정이어도 된다.
2. **사진에서 준비물 찾기**를 누르고 첫 외부 전송 안내를 확인한다. 현재 후보6종의 초안을 만든다.
3. 후보 이름·수량·메모를 검토하고 **선택 N개 추가**를 누른다. 수량 기본1은 AI가 센 값이 아니다. 불확실/동종/동명은 기본 미선택, 필요하면 해당 후보의 별도 추가에 명시 동의한다. 검토 취소/0선택은 기존 목록을 바꾸지 않는다.
4. 실제 가방에 넣은 항목은 출발 완료로 직접 체크한다. AI 판정은 완료 체크를 바꾸지 않는다. 지원 외/사진 밖 물품은 **준비물 추가**로 수동 등록한다.

### 복귀에서 같은 목록 대조

1. 복귀 대상을 확인하고 복귀 사진을 촬영/선택·확정한다. 자동 생성 항목은 종류가 함께 저장돼 다시 지정할 필요가 없다.
2. **사진 분석**을 실행하고 판정 보기에서 원래 판정/사용자 수정/복원을 검토한다. 사진에서 보이는 것과 실제 회수/수납은 별개이며 복귀 완료를 직접 체크한다.
3. 기존 미연결 수동 항목은 수동 점검하거나 메뉴의 사진 분석 종류를 명시적으로 선택한다. 출발의 기존 등록 목록 대조도 보조 행동으로 유지한다.

같은 사진 재분석 실패/취소는 이전 유효 판정/수정/후보를 유지하고, 새 사진은 해당 단계의 이전 판정만 미적용이다. 새 사진/재분석이 기존 등록 항목·두 체크·기록을 지우지 않는다. 응답의 로컬 저장만 실패한 재시도는 SDK 호출 없이 저장한다. 취소/40초 종료는 공급자 처리/과금 취소를 보장하지 않는다.

사진 생략/AI 실패 후에도 수동 등록·체크·사진 보관·기록 저장을 사용할 수 있다. 현재 점검 기록은 사진/AI 판정을 포함하지 않는 수동 snapshot이며 AI 포함 기록 확장은 후속이다. 실제 검증/한계는 [출발 생성 보고](DEPARTURE_DISCOVERY_STATUS.md)를 참조한다.

## 8. 시간 초과 진단

2026-10-31 개발용 단계 로그를 추가했다. 기존40초 대기·앱 자동 생성 재요청0회·늦은 결과 미채택·직접 체크/사진/기록 보존 정책은 바꾸지 않았다. AI_DIAG 로그는 debug 빌드에서 고정 단계명과 경과 시간만 기록하고 UID·토큰·API 키·사진/물품/프롬프트/응답·오류 본문은 기록하지 않는다.

Logcat에서 Pixel 기기를 선택한 뒤 다음으로 검색한다.

```text
package:com.example.chaenggyeotshot AI_DIAG
```

- coordinator image_prepare_begin/end: 로컬 사진 검사/전송 파생본 준비.
- gateway app_check_activate_begin/end: App Check 제공자 활성화. end가 있어도 유효한 토큰 발급까지 증명하지는 않는다.
- gateway sdk_generate_begin/end: SDK generateContent 진입/반환. 이 구간에는 SDK 내부의 App Check/사용자 인증 토큰 준비·네트워크 전송·모델 응답 대기가 포함된다. begin만 보고 실제 사진 업로드나 서버 수신 완료로 단정하지 않는다.
- coordinator app_wait_timeout: 앱의40초 대기가 끝남. Google 요청 취소·과금 취소를 뜻하지 않는다. 이후 SDK end가 늦게 나올 수 있고 그 결과를 다른 사진/계정에 적용하지 않는다.

시간 초과만 보고 모델을 바꾸거나 대기 시간을 늘리지 않는다. 먼저 디버그 토큰 등록/재실행·에뮬레이터 부팅/인터넷·각 단계 로그를 대조한다. 재시험은 사용자가 한 번 요청하며 자동으로 반복하지 않는다. 토큰이 나온 전체 로그나 사진/응답을 채팅·소스에 복사하지 않는다.


2026-10-31 추가 결과: 사용자 승인 합성1회는43.745초에 정상 응답했다. App Check/사용자 토큰·SDK countTokens 접근도 확인했다. 이 진단 당시40초와3.8Flash/low를 유지했다. 이후 비교 및 기본값 선택은 위 최신 실행 절과 Flash-Lite 보고를 따른다.3.8Flash는 MINIMAL을 지원하지 않으므로 해당 옵션으로 낮추지 않는다. 앱 밖 일회성 연결/생성 진단은 제품 코드에서 제거했으며 추가 실제 호출은 별도 범위 확인이 필요하다. 상세 결과는 [AI 구현/검증 보고](AI_ANALYSIS_STATUS.md)를 따른다.
