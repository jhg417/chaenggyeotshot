# 비밀번호 재설정 Implementation Plan

> 승인된 v0.1을 현재 채팅에서 순서대로 구현한다. 실행 방식은 superpowers:executing-plans이며, 새 구현 승인을 반복 요청하지 않는다.

**Goal:** 기존 계정의 비밀번호 재설정 메일 요청·중립 안내·60초 재요청 간격을 추가한다.

**Architecture:** AuthGateway/FirebaseAuthGateway 경계를 확장하고 AuthPage가 요청 잠금·화면 세대·재요청 시각을 소유한다. PasswordResetForm은 표현만 담당한다. AuthGate의 기존 세대 값을 비로그인 화면 키에도 사용한다. 업무 저장소에는 접근하지 않는다.

**Tech Stack:** 기존 Flutter/Dart·Material 3·Firebase Authentication·flutter_test·Auth Emulator. 새 패키지 없음.

**Spec:** [승인 설계](../specs/2026-11-01-password-reset-design.md) PR-01~08, PR-AC01~12.

## Global Constraints

- 사용자 v0.1 구현 승인, 재요청 60초. 현재 APP_PROJECT26/기능 브랜치에서 기존 미커밋 변경을 보존한다.
- 기존 블루·화이트·로그인/회원가입·업무 UI와 SQLite v9·모든 값/ID/UID·두 체크·대상/전용·사진·AI/점검 기록 보존.
- API 키/비밀번호/재설정 링크·코드·실제 UID를 출력/커밋하지 않는다. 실제 클라우드 메일 수신 시험은 지정/승인된 전용 수신 주소 없이는 실행하지 않는다.
- 사진 품질 시험 보류. 실제 AI 요청 0회. Android 통합은 별도 시험 DB/사진과 --no-uninstall 사용.
- 새 서버/패키지/DB 마이그레이션 없음. 다른 작업의 변경을 섞어 커밋·푸시하지 않는다.

## Review Focus

1. 화면을 떠나 재진입하는 동안 진행 요청이 남아 있어도 중복 발송/다른 모드 오류 표시가 없어야 한다. Task 2의 지연 성공/실패/재진입 시험.
2. 이메일 편집·모드 왕복·백그라운드 복귀가 60초 간격을 우회하지 않아야 한다. Task 2의 시간·수명 시험.
3. 한 프레임의 null→계정→null도 이전 비로그인 상태를 폐기해야 한다. Task 2의 AuthGate 세대 시험.
4. 미가입/비활성 계정은 중립 안내로 처리하지만 연결 오류는 입력을 남겨야 한다. Task 1 SDK 어댑터와 Task 2 화면 시험.
5. 재설정 후 동일 UID가 기존 자료를 계속 읽고 다른 UID는 접근하지 못해야 한다. Task 3의 로컬 SDK/별도 SQLite·파일 시험.

## Task 1 인증 계약과 SDK 어댑터

**Files:** auth_gateway.dart, firebase_auth_gateway.dart, 모든 implements AuthGateway 시험 fake, 신규 test/password_reset_gateway_test.dart.

**Interfaces:** AuthFailure(message, {String? code}) 기존 호출 호환. AuthGateway.sendPasswordResetEmail(String email) → Future<void>. 요청 제한의 내부 코드는 reset-rate-limited.

- [x] 기존 인증 화면 시험을 기준으로 실행한다.
- [x] 어댑터 시험: trim/한국어 설정/단일 발송, user-not-found/user-disabled 중립 완료, 연결/요청 제한/알 수 없는 오류 안전 매핑, 기존 로그인 오류 불변을 작성한다.
- [x] 새 계약이 없어 실패하는 것을 확인한다.
- [x] 실제 주입 FirebaseAuth에서 setLanguageCode('ko')와 sendPasswordResetEmail을 사용한다. 기존 signIn/register/signOut 매핑은 유지한다.
- [x] 모든 인증 fake에 상태 변경 없는 재설정 메서드를 추가한다. 기존 fixture 상태 전환 코드를 재작성하지 않는다.
- [x] test/password_reset_gateway_test.dart 및 test/auth_ui_test.dart를 실행해 통과를 확인한다.

## Task 2 화면·60초 간격·수명

**Files:** auth_page.dart, 신규 password_reset_form.dart, app.dart의 비로그인 화면 key, 신규 test/password_reset_ui_test.dart.

**Interfaces:** AuthPage가 별도 이메일 컨트롤러·진행 잠금·표시 세대·완료 당시 이메일·재요청 목표 시각을 소유한다. 테스트를 위해 기본 DateTime.now와 호환되는 선택적 now 함수를 주입한다. 폼은 컨트롤러/상태/콜백만 받고 Firebase/DB를 직접 사용하지 않는다.

- [x] 진입 버튼/필수 이메일/공백 제거/무요청 복귀를 시험하고 기존 코드에서 진입 실패를 확인한다.
- [x] 60초 전후·이메일 변경·화면 왕복·제한 오류·백그라운드 복귀·재요청 수동성을 시험한다.
- [x] 지연 응답/다른 모드 입력 보존·null→계정→null·완료 복귀 시 이메일 전달/옛 비밀번호 비움 시험을 작성한다.
- [x] 기존 레이아웃에 진입 버튼만 추가하고 재설정 전용 폼을 연결한다. Android 뒤로 가기는 재설정에서 로그인으로 복귀한다.
- [x] 요청 완료/제한 시 목표 시각 +60초, 초 단위 표시와 앱 복귀 시 재계산. 타이머/컨트롤러/observer를 dispose한다.
- [x] 320px·글자2배·키보드에서도 스크롤/조작 가능성을 시험한다.
- [x] 새 화면 시험과 기존 인증/UID/묶음 화면 회귀를 확인한다.

## Task 3 Android·보존·문서·최종 검토

**Files:** 신규 integration_test/password_reset_test.dart, PROJECT_CONTEXT.md·AGENTS.md·README.md·설계 상태·docs/PASSWORD_RESET_STATUS.md.

- [x] Auth Emulator의 전용 계정/별도 DB/합성 파일로 요청→재설정→같은 UID 재로그인·기존 자료 유지·다른 UID 차단을 검증한다. 실제 메일은 보내지 않는다.
- [x] 변경 Dart만 포맷한다. 전체 호스트 시험과 analyze --no-pub를 실행한다.
- [x] Android 통합은 기존 runner의 test --no-pub --no-uninstall --device-id=<확인한 ID>로 실행한다.
- [x] 일반 APK를 빌드한다. 실제 자료가 있는 기기의 업데이트는 기존 승인 로컬 보존 범위와 최신 전후 비교 후 install -r만 사용한다.
- [x] 정상 앱에 hot reload 또는 hot restart를 수행하고 연결/실행 범위를 확인한다. 사용자 로그아웃·메일 발송·AI 분석은 누르지 않는다.
- [x] 승인 정책과 실제 결과/미검증을 문서화한다. 사진 품질 시험 보류 유지.
- [x] 기준 파일 해시/변경 목록으로 무관한 변경 부재를 확인하고 승인 범위의 diff를 별도 검토한다. 기존 미커밋 변경과 합쳐 커밋하지 않는다.

## 검증 명령

기존 SDK 경합 방지 runner `./work/multi-photo-implementation/run_flutter_locked.ps1` 사용:

- `test --no-pub --concurrency=1 --reporter=expanded test/password_reset_gateway_test.dart test/password_reset_ui_test.dart test/auth_ui_test.dart`
- `test --no-pub --concurrency=1 --timeout=60s --reporter=expanded`
- `analyze --no-pub`
- `build apk --debug --no-pub --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true`

명령의 실제 결과는 docs/PASSWORD_RESET_STATUS.md와 Git 제외 work/password-reset-implementation에 남긴다. 미실행을 통과로 쓰지 않는다.
