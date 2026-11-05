# UX/UI 5가지 개선 구현·검증

2026-11-01 · 사용자 적용 승인 · PROJECT_CONTEXT1.30 / AC-079~080

변경사항:
1. 복귀 대상 관리창의 고정 높이를 없애고 설명·항목을 함께 스크롤하며 스위치에 물품명/용도를 제공한다.
2. 출발 상단에서 아래 사진 영역으로 바로 이동한다. 사진 선택·분석은 사용자가 별도로 실행한다.
3. 묶음 후보는 접혀 있어도 수량 확인이 보이며, 편집하면 기존처럼 재확인한다.
4. 복귀 확인창은 물품/수량/직접 체크를 우선 표시하고 사진 판정·근거 펼침을 한 줄로 정리한다.
5. 빈 후보·분석 대기·쉬운 용어/날짜·여행 카드 줄바꿈·비밀번호 보기/숨기기를 정리한다.

새로운 제안: 없음. 사진 품질 시험은 계속 보류한다.

## 파일과 경계

| 파일 | 변경 역할 |
|---|---|
| lib/features/trips/return_targets_dialog.dart | 한 스크롤의 반응형 관리창, 물품명 스위치·수정 메뉴 레이블 |
| lib/features/trips/trip_workspace.dart | 출발 사진 바로가기/스크롤, 빈 목록 안내, 여행 카드 완료 수 줄바꿈 |
| lib/features/bundles/bundle_widgets.dart | 접힌 수량 확인, 후보 없음/실패·대기/중복 열기 방지, 사진 시각/용어·판정 정보 |
| lib/features/bundles/bundle_coordinator.dart | UI의 늦은 조회 차단용 읽기 전용 contextGeneration getter 1개 |
| lib/features/trips/return_review_dialog.dart | 직접 체크와 별개의 판정 근거 펼침 |
| lib/features/auth/auth_page.dart | 두 비밀번호 보기 토글, 모드 전환 시 숨김, 일반 보안 안내. 실제 Firebase 정책 수치/검증은 변경하지 않음 |
| test/return_targets_layout_test.dart, test/ux_photo_navigation_test.dart | 배치/스위치 이름/키보드 마지막 항목·0/1/100항목 바로가기·빈 후보/취소 조회 |
| 기존 관련 UI 시험7개 | 후보 재확인·보기 입력 보존·복귀 근거, 사진 스크롤/실제 FFI 저장 완료 대기 |
| PROJECT_CONTEXT.md, AGENTS.md, README.md, 실행 계획 | 승인 범위·사용 경로·실제 검증/제한 연결 |

DB 스키마·모델/속성·인증 gateway·저장소·사진 파일/SDK gateway·AI 모델/프롬프트/해상도·의존성·Android 설정을 변경하지 않았다. 기본 상태 관리/Navigator·블루/화이트 색상·원본 사진·수량 기본1/직접 확인·동종/동명 기본 제외 정책을 유지한다. 단일 사진 후보에는 원래 별도 quantityConfirmed 속성이 없으므로 새 필수 정책을 추가하지 않았다.

사진 바로가기는 기존 사진 영역을 드러내는 UI 동작이다. 지연 생성 영역은 먼저 스크롤로 생성한 뒤 노출한다. 자동 사진 선택/AI 요청을 하지 않는다. 후보 조회는 UID/단계/세대를 재검사하고 조회 중 중복 열기를 막는다. 근거 접힘·비밀번호 보기에는 데이터 저장 부작용이 없다.

## 실제 검증

실행기는 기존 work/multi-photo-implementation/run_flutter_locked.ps1이며 명령은 프로젝트 최상위에서 실행했다. 로그는 Git 제외 work/ux-ui-implementation/에 보관한다.

| 명령/확인 | 결과 |
|---|---|
| 설치 SDK dart format --output=none --set-exit-if-changed 변경 Dart 파일15개 | 0변경·exit0 |
| flutter test --no-pub --concurrency=1 --reporter expanded | 최종366개 통과·조건부1개 skip·실패0, 2분19초. full-tests-complete.log |
| flutter analyze --no-pub | 정적 분석 문제 없음·exit0. analyze-final.log |
| flutter build apk --debug --no-pub --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true | 최종 debug APK 빌드·install -r 성공. build-android-final.log |
| emulator-5554 / Pixel9Pro / API37.1 | 여행 카드, 출발 바로가기, 3사진 원본 비율 썸네일/날짜, 복귀 근거 접힘/펼침, 대상 관리 실제 배치 확인 |
| 실제 Android 접근성 트리 | 스위치4개 모두 물품명+‘복귀 점검 대상’ 제공 확인. 실제 TalkBack 조작 시험과 구분 |
| Dart MCP hot_reload / get_runtime_errors | 두 차례 hot reload 성공·실행 오류 없음. 최종 APK 재설치/재실행 확인 |

화면/회귀 시험은 저장 성공 후 반영·실패 입력 유지·취소·UID 전환/늦은 응답·수량 변경 후 재확인·독립 체크·기록 불변을 포함한다. 새 관리창 시험은400×850/320×640 글자2배/640×320 글자2배와 9항목·키보드260px에서 마지막 스위치/닫기를 확인했다. 실제 앱에서는 체크/수량/대상/사진/기록을 변경하거나 AI를 요청하지 않고 조회/이동만 했다.

## 시행착오와 구분

- 제품 수정 전 기준 전체 시험은 기존 묶음 화면 시험이 가상 SQLite 정리에서 잠금 경고 후 멈춰 종료했다. 화면/UID 폐기 뒤 비동기 작업을 배출한 후 시험 DB를 닫게 보완했다. 실제 앱 DB를 삭제/초기화하지 않았다.
- 상단 안내로 기존 사진 버튼이 화면 아래로 내려간 두 시험은 경로 전환 완료 후 정확한 CustomScrollView를 스크롤하도록 보완했다.
- 기존 단일 사진 동명2후보 저장 시험은1초 고정 대기에서 간헐 실패했다. 실제 저장 완료 조건의 한도를5초로 늘렸고 독립 실행2초에 통과했다. 제품 저장 지연/정책은 바꾸지 않았다.
- 정적 분석에서 커스텀 current() 검사만으로는 BuildContext의 생존이 추론되지 않아 명시적 mounted 검사를 추가했다.
- 독립 코드 리뷰 후 무효화된 후보 조회의 빈 안내와 키보드/마지막 항목 검증을 추가했다. 미해결 지적은 없다. 리뷰가 실행 환경/실서비스 검증을 대신하지 않는다.

## 데이터·작업 보존

이전에 승인한 PC 로컬 보존 범위에서 DB와 앱 전용 사진만 Git 제외 work/ux-ui-implementation/device-preservation에 보관했다. 인증 파일·토큰은 수집하지 않았다. before/after1은 v9/23테이블, 여행1·준비물4·점검 기록1과 현재/기록 사진5개이며 기기/PC SHA-256 일치·무결성ok/FK위반0이다. 최종 업데이트/실행 뒤 **23개 테이블 모든 열/값/ID/UID·체크·대상/전용·사진 참조·원래/수정 판정·기록, DDL/인덱스/시퀀스가 동일하고 사진5개 경로/바이트도 동일**하다. DB 파일의 물리 바이트 동일과 테이블 값 동일을 혼동하지 않는다. comparison-after1.json에 근거를 남겼다.

시작의 Git 변경과386파일 해시·관련 파일 사본을 before-files.json/before/에 보관했다. 태스크 차이는 Git HEAD의 오래된 전체 변경과 구분한다. source-audit.json으로 무관한 기존 파일 변경이 없음을 확인한다. 커밋·푸시는 수행하지 않는다.

## 미검증·인계

- 실물 Android·실제 TalkBack/외장 키보드·다른 OS 버전은 미검증이다. 큰 글자/가로/키보드는 호스트 위젯 시험으로 검증했다.
- 이번 별도 Android integration_test는 실행하지 않았다. 실제 사용자 앱은 install -r·hot reload·읽기 전용 배치를 확인했다. 추후 통합 시험도 별도 DB/--no-uninstall을 유지한다.
- 사진 품질 시험은 보류 중이며 실제 AI/메일 요청0회다. 분석 중 표시는 기존 coordinator의 상태에 연결하고 UI 시험의 분석은 모의 gateway다. 실제 모델 대기/인식 정확도 재측정으로 확대하지 않는다.
- 전체 시험의 조건부 skip은 PHOTO_MIGRATION_SNAPSHOT(v4 보존본) 경로 미지정 항목이다. 현재 v9 실제 자료 보존과 별도다.
- UI 채팅은 새 상단 바로가기·수량 확인·복귀 근거 접힘·접근성 레이블을 유지한다. 기능 채팅은 contextGeneration을 읽기 경계에만 쓰고 기존 저장/UID 검사를 대체하지 않는다.

## 최종 완료 기록

- 최종366개 통과/조건부1개 skip·분석 정상·15Dart 포맷0변경·APK 빌드/데이터 유지 업데이트·hot reload/일반 재실행 확인.
- 실제 v9의23테이블 전체 내용/구조/ID·사진5개 바이트 보존 확인, 신규 테이블0개. DB 초기화/앱 제거/복원본 덮어쓰기 없음.
- 실제 AI·사진 품질·메일 요청0회. 원래 모델/해상도/프롬프트/설정·Firebase 인증 경계 유지.
- 기존 미커밋 변경 보존, 별도 커밋/푸시/병합 없음. 기존 작업 폴더를 유지했고 단일 사진에는 새 수량 확인 정책을 도입하지 않았다. 실제 실행/전체 시험은 주 작업에서 확인하고 실물 TalkBack/실서비스 품질은 미검증으로 남긴다.
