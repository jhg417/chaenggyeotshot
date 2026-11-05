# 비밀번호 재설정 구현과 검증

2026-11-01 · 사용자 v0.1 승인 · PROJECT_CONTEXT1.29 · FR-029 / BR-038 / AC-075~078

변경사항:
- 로그인에 ‘비밀번호를 잊으셨나요?’와 이메일 요청 폼·중립 안내·실패 입력 보존을 추가했다.
- 완료/요청 제한 뒤60초 간격을 화면 왕복/주소 편집/앱 복귀에도 유지하고 진행 중 중복·자동 재발송을 막는다.
- 같은 FirebaseAuth SDK와 기본 웹 처리 경로를 사용하고 모드/세션의 늦은 결과를 차단한다.
- SQLite v9·기존 UI/모델/사진/준비물/출발·복귀 체크/기록과 기존 미커밋 변경은 유지했다.

제안:
- 승인된 전용 계정/수신 주소에서 실제 메일·스팸함·기본 웹페이지·한국어·새 비밀번호 로그인을 확인한다.
- Firebase 콘솔 템플릿/작업 URL·가입 여부 보호 설정은 아직 확인하지 않았다.
- 6종 사진 품질 시험은 계속 보류한다. 이번 실제 외부 AI 요청은0회다.

## 동작과 파일

[승인 설계](superpowers/specs/2026-11-01-password-reset-design.md)·[실행 계획](superpowers/plans/2026-11-01-password-reset.md)을 따른다.

| 파일 | 변경 |
|---|---|
| lib/features/auth/auth_gateway.dart | 재설정 메서드, 기존 호출과 호환되는 AuthFailure 선택적 code |
| lib/features/auth/firebase_auth_gateway.dart | trim·한국어·공식 SDK 호출, 미가입/비활성 계정의 중립 완료와 재설정 전용 오류 |
| lib/features/auth/auth_page.dart | 기존 폼 보존, 재설정 잠금/입력/표시 세대/완료 이메일/60초 목표 시각·앱 복귀 재계산·뒤로 이동 |
| lib/features/auth/password_reset_form.dart | 기존 테마의 이메일 전용 폼·상태·읽을 수 있는 안내. SDK/DB 직접 호출 없음 |
| lib/app.dart | 비로그인 AuthPage에도 기존 인증 세대 key 적용 |
| test/password_reset_gateway_test.dart·password_reset_ui_test.dart | 새24개, 요청/개인정보/입력·대기·수명·작은 화면 회귀 |
| integration_test/password_reset_test.dart | 로컬 Auth Emulator·별도 DB/합성 사진의 SDK 시험과 Android 실제 화면 시험 |
| 기존 AuthGateway fake | 새 메서드 구현만 추가, 기존 인증/여행 fixture 동작 유지 |
| PROJECT_CONTEXT.md·AGENTS.md·README.md·승인 설계/계획 | 승인 정책·사용 경로·실제 검증/미검증 반영 |

60초는 같은 AuthPage 수명 동안의 메모리 대기이며 서버 전체 할당량/앱 재시작 뒤 제한이 아니다. 서버 요청 제한은 별도로 처리한다. 요청 처리 안내가 메일 수신·비밀번호 변경 완료를 뜻하지 않는다. 실제 비밀번호는 이메일 링크의 Firebase 페이지에서 변경하고 사용자가 앱으로 돌아와 로그인한다. 자동 로그인·새 계정 생성·DB 마이그레이션은 없다.

## 실제 수행한 검증

기존 SDK 경합 방지 runner `./work/multi-photo-implementation/run_flutter_locked.ps1`을 사용했다. 원문 로그·보존본은 Git 제외 `work/password-reset-implementation/`에 분리했다.

| 대상 | 실제 명령과 결과 |
|---|---|
| 기준 인증 | `test --no-pub --concurrency=1 --reporter=expanded test/auth_ui_test.dart`: 기존8개 통과 |
| RED→GREEN | gateway 새 계약/code 부재와 UI 진입 버튼 부재를 먼저 확인한 뒤 구현. 신규 gateway11개+UI13개·기존 인증8개, 관련32개 통과(ui-green.log) |
| 전체 호스트 | `test --no-pub --concurrency=1 --timeout=60s --reporter=expanded`: **355개 통과/조건부1개 건너뜀**(full-host.log). 조건부는 기존 PHOTO_MIGRATION_SNAPSHOT 미지정 선택 시험이며 새 실패가 아님 |
| 포맷 | 변경 Dart22개와 신규 Android 시험 파일을 SDK dart format으로 정리. 무관한 전체 포맷 없음 |
| 정적 분석 | 최종 `analyze --no-pub`: **No issues found**(analyze-final.log) |
| Android | `test --no-pub --no-uninstall --device-id=emulator-5554 --timeout=120s --reporter=expanded integration_test/password_reset_test.dart`: **고유2개 통과**(android-reset-final.log). 초기 SDK1개 시험을 반복 수로 더하지 않음 |
| Android UI | 같은 블루·화이트 폼의 글자2배·이메일·진행 중 뒤로 이동/재진입 잠금·늦은 결과 미채택·수동 재요청 대기 확인. 외부 메일 호출 없는 fake |
| 실제 SDK 로컬 경로 | 이름이 별도인 FirebaseApp·demo-chaenggyeotshot Auth Emulator. 메일 요청→로컬 코드로 재설정→옛 비밀번호 실패/새 비밀번호 성공·같은 UID·타 UID 접근 차단 확인. 실제 메일은 발송되지 않음 |
| SDK 시험 자료 | 별도 임시 DB의 모든 테이블 값/DDL/시퀀스, 여행/물품 속성·다른 단계 체크·복귀 제외/전용·기록2건과 합성 단계 사진2개의 바이트 동일. AI/묶음·기록별 독립 사진 행을 이 fixture에서 채운 것은 아님 |
| 일반 APK | `build apk --debug --no-pub --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true`: 성공(build-general.log). 시험 타깃 APK를 일반 main으로 교체 |
| 업데이트/실행 | emulator-5554에 `adb install -r` 성공. 일반 main 실행 후 Dart MCP VM 연결·**hot reload 성공 / runtime errors 없음**. 앱 프로세스 foreground 확인. 로그아웃·실제 메일/AI/체크/사진 조작 없음 |
| 실제 자료 | before/after1(시험 뒤)/after2(일반 앱 복원·reload 뒤)의 **기존23테이블 전체 값·ID/UID·DDL/인덱스/시퀀스 동일**, **사진5파일 바이트 동일**, 무결성/FK 정상. 새 테이블0. 아래 범위 참조 |
| 변경 범위 감사 | 작업 전379파일 중356개 바이트 동일, 나머지는 승인된 인증/세대 key·fake·문서만 변경. 신규6파일. 변경 Dart23개 최종 format --output=none --set-exit-if-changed 0변경, 로컬 문서 링크 정상 |
| 독립 코드 검토 | 인증 소스/세대 key·새 시험·승인 요구사항 검토에서 중요한 발견0. fixture의 AI 행 미채움과 실제 메일 미검증은 별도 제한으로 반영 |

최초 UI 시험의 두 실패는 입력 수정 뒤 프레임 반영을 기다리지 않은 경우와 paused→resumed를 바로 호출한 시험의 생명주기 순서 오류였다. 실제 inactive/hidden 전환과 pump를 반영했으며 제품 기대값을 완화하지 않았다. 정적 분석의 중괄호 안내2곳은 수정 후 최종 문제 없음을 확인했다. 기존 KGP 이행 경고와 최초 Android SDK XML 버전 안내는 남아 있으나 빌드는 성공했다. 관련 없는 SDK/Gradle/패키지를 변경하지 않았다.

## 실제 자료 보존 범위

기존 허용 범위의 앱 DB와 app_flutter/photos만 PC 로컬 Git 제외 폴더에 복사했다. 인증 preferences/토큰·전체 AVD는 복사하지 않았다. 원래 앱 제거·DB 초기화·사용자 사진 삭제를 하지 않았다. 모든 재설정 SDK 조작은 별도 이름의 데모 FirebaseApp에서 수행해 기존 실제 계정의 비밀번호나 인증 설정을 바꾸지 않았다.

실제 원본에는 여행1/준비물4/점검 기록1과 현재·기록 사진5파일이 있었다. 기존 원래/수정 AI·발견·묶음/사진별 판정/대상/전용·기록 첨부를 포함한23테이블을 전후 비교했다. 각 행 값·구조·기기↔PC 사진 해시·기록 파일을 보존했다. 일반 앱을 마지막으로 다시 실행해 두었다.

원본 사진을 모델에 보내거나 사용자 체크·사진 교체·새 기록 저장을 누르지 않았다. 일반 앱의 홈 텍스트 자동 읽기는 uiautomator가 XML을 반환하지 않아 확인하지 못했으며, 프로세스 활성/VM 실행과 별도 Android UI 시험 범위만 확인했다.

## 미검증과 인계

- 실제 클라우드 메일 발송·수신/스팸 분류·기본 웹페이지·언어·링크 만료/사용 후 동작, 실제 콘솔 템플릿/작업 URL·가입 여부 보호/서버 할당량은 미검증이다. Emulator/모의 시험을 이 검증으로 대체하지 않는다.
- 실물 휴대전화·실제 TalkBack 사용은 확인하지 않았다. 화면 시험은 WidgetTester 및 Pixel_9_Pro Android 에뮬레이터에서 수행했다.
- UI 디자인 채팅의 공유 지점은 auth_page.dart·새 password_reset_form.dart와 app.dart의 세대 key다. 공통 테마·trip_workspace.dart·사진 UI·저장소/스키마·Firebase/Android 설정·의존성은 바꾸지 않았다.
- 이전 미커밋 작업과 이번 변경을 합쳐 커밋/푸시하지 않았다. 설계·구현·로컬 SDK 검증 완료와 실서비스 메일 확인을 구분한다.
