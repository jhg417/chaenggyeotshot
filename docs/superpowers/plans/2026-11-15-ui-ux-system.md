# 전체 UI/UX 권장안 A 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. 기존 미커밋 변경을 보존하고 아래 소유 파일을 나눠 작업한다.

**Goal:** 승인된 상세 설계 v0.1의 A와 R1~R5를 기존 블루·화이트 Flutter UI에 적용한다.

**Architecture:** controller/coordinator·DB·인증은 유지한다. 표현 위젯과 기존 콜백 연결만 바꾸고, 현재 사진/기록 사본의 검증 경계 안에서 확대 공통 위젯을 재사용한다. 기존 최신 작업이 미커밋 상태이므로 지정된 기능 브랜치의 현재 파일을 기준으로 작업 전 사본·해시를 보관하고 이번 차이를 별도로 검토한다.

**Tech Stack:** Flutter 3.47.5 / Dart 3.13.4 / Material 3 / 기존 패키지.

**Spec:** [승인 상세 설계 v0.1](../specs/2026-11-15-ui-ux-system-design.md), [분석](../../reviews/2026-11-15-ui-ux-analysis.md).

## Global Constraints

- SQLite v12/schema3/기록format0~3·31앱테이블·기존 행/ID/UID/파일·두 체크·별표·불변 기록을 유지한다. DB/저장소/모델 변경 없음.
- 원본 사진·미리보기2048/카드512/선택256·분석1024px·모델/프롬프트/40초 유지. 새 패키지/SDK 업그레이드 없음.
- 저장 성공 후 표시·실패 입력 유지·명시 동의·늦은 응답/UID 세대·수량 확인·중복 동의·복귀 초안을 유지한다.
- PC 합성 자료/별도 시험 DB만 사용. 실물/기기 설치·실제 AI/사진 품질 시험은 계속 보류한다.
- 기존 미커밋 변경을 보존하며 이번에는 커밋/푸시하지 않는다. Flutter 명령은 기존 SDK 잠금 wrapper로 직렬화한다.

## Review Focus

1. 동명 메모가 같거나 비어도 canonical 순서의 구별값과 스위치 대상 ID가 안정적이어야 한다.
2. 320dp·글자200%·키보드에서 고정 행동이 본문/입력을 가리지 않고 긴 선택 목록을 확정할 수 있어야 한다.
3. 근거 확대를 잠시 덮었다 돌아와도 후보 수량 확인·중복 동의·복귀 초안을 보존하며 다른 세션 사진을 열지 않아야 한다.
4. 저장만/전송 취소·미확인/보호 상태에서 SDK 요청을 추가하거나 실패를 성공으로 보이지 않아야 한다.
5. 긴 기록의 첨부 바로가기/읽기 오류·사진 제외 안내가 현재 사진/별표를 과거 기록에 섞지 않아야 한다.

## Task 1: R1·R2 여행·선택 화면

**Files:** trips/return_targets_dialog.dart, trip_import_picker.dart, trip_create_dialog.dart, trip_workspace.dart 및 관련 화면 시험.

**Interfaces:** `duplicateItemQualifiers(List<PackingItem>)` 재사용, 기존 TripController/TripDetailController 콜백 불변. 새 저장 인터페이스 없음.

- [x] 동명 구별/체크·별 보존, 30개 가져오기에서 선택 수·확정 행동의 접근을 검사하는 화면 시험을 먼저 추가하고 실패를 확인한다.
- [x] 대상 행 메모/고정 번호·Semantics, 가져오기 본문 스크롤/고정 요약·행동, 앱바 단계 맥락을 적용한다. 성공 조회0개일 때만 빈 가져오기 동선을 덜어낸다.
- [x] 관련 `return_targets_layout_test.dart`, `trip_import_ui_test.dart`, 신규 UI 시험을 실행한다. Expected: 실패0, 기존 가져오기 원자 저장/0개 정책 유지.

## Task 2: R3·R4 사진 편집·확대

**Files:** bundles/bundle_widgets.dart, 새 photos/photo_zoom_viewer.dart, 관련 사진 시험(해당 작업 담당).

**Interfaces:** `PhotoZoomViewer({Key? key, required Widget child})`는 파일/DB/SDK를 모르는 StatefulWidget. 기존 `showStagePhotoZoom` 인자·파일 검증·재시도/디코딩 경계 불변.

- [x] 사진 확대 버튼·변환 초기화 및 320dp/200% 편집에서 저장/취소/관리 접근 시험을 먼저 실행해 실패를 확인한다.
- [x] 제스처+축소/맞춤/확대48dp, 사진 관리 접힘과 입력/확정 행동 위계, 작은 화면 전면 표현을 구현한다. 초안/빈묶음 확인/저장 후 별도 동의 유지.
- [x] 관련 `bundle_photo_preview_test.dart`, `bundle_workspace_test.dart`, 신규 사진 UI 시험을 실행한다. Expected: 실패0·실제 AI0·원본/파생 제한 불변.

## Task 3: R2·R4 자유 후보·복귀 대조

**Files:** open_items/open_widgets.dart 및 관련 자유 품목/초안 시험(주 담당).

**Interfaces:** 기존 OpenCoordinator·OpenDiscoveryDialog·요청 snapshot/프로필 저장 경계 유지. Task2의 `showStagePhotoZoom` 재사용, 후보의 분석 당시 사진 ID만 전달한다.

- [x] 후보 입력/수량확인/중복동의/펼침·스크롤의 사진 왕복과 복귀 대조 선택 수 접근 시험을 먼저 실행해 실패를 확인한다.
- [x] 전송 요약/행동을 본문과 분리하고 후보의 해당 사진 보기만 연결한다. 수량/독립 확인은 접힘 밖, 미확인 이름은 명시 저장을 유지한다.
- [x] `open_widgets_test.dart`, `open_workspace_test.dart`, `open_analysis_flow_test.dart`, `return_review_ui_test.dart` 및 신규 UI 시험 실행. Expected: 실패0·새 암묵 SDK 요청0.

## Task 4: R5 기록 첨부·오류 접근

**Files:** records/record_pages.dart, save_record_dialog.dart, record_evidence_widgets.dart 및 관련 기록 시험(해당 작업 담당).

**Interfaces:** Task2의 `PhotoZoomViewer(child: ...)`를 기존 기록 파일 검증 안에서 사용. 기록 읽기/독립 사본/삭제/StorageHealth 콜백 불변.

- [x] 긴 당시 목록에서도 첨부 바로가기와 하단 오류/명시 제외 행동에 접근하는 시험을 먼저 실행해 실패를 확인한다.
- [x] 목록 우선+상단 첨부 이동, 접힘 밖 상태 구분, 실패 행동 위치를 개선하고 기록 확대 버튼을 적용한다.
- [x] `record_ui_test.dart`, `record_evidence_ui_test.dart`, 신규 기록 UI 시험 실행. Expected: 실패0·format0~3/독립 사본·현재 상태 보존.

## Task 5: PC 회귀·렌더·문서/독립 리뷰

**Files:** 이번 변경 Dart만 포맷; docs/UI_UX_SYSTEM_STATUS.md·PROJECT_CONTEXT·AGENTS에 실제 승인/검증 범위 추가.

**Interfaces:** 기존 locked Flutter runner, 정상 lib/main.dart 빌드, 합성 flutter-tester 전용 진입점. 기기 실행/설치 없음.

- [x] 변경분만 포맷하고 관련 시험·전체 시험·정적 분석을 실행한다. Expected: 시험 실패0·정적 분석 문제0. 외부 v4 보존본 조건부 제외는 그대로 보고한다.
- [x] 합성 Flutter 화면 320/360/412dp·100/150/200%와 키보드/오류를 렌더한다. PC `--device-id=flutter-tester`의 실제 deviceId를 검증하고 hot reload를 실행한다.
- [x] 필요 정상 debug APK를 빌드한다(실제 연결/생성 시험이 아님). 기존 Android/설정/저장 계층의 작업 전 해시를 비교한다.
- [x] 범위별 독립 코드 리뷰를 받고 중요한 발견은 재현 시험→수정→회귀로 처리한다. 미해결 제안·실물/AI/품질 미검증은 보고한다.

## 진행 기록

상세 로그/작업 전 사본은 Git 제외 `work/ui-ux-system-implementation-2026-11-15/`에 둔다. 이 계획은 사용자 구현 요청을 바로 수행하기 위한 것으로 재승인 대기 단계를 추가하지 않는다. 시안의 검토용 화면/상태 선택기·설명 토글·합성 로직은 제품에 이식하지 않는다.

완료 확인(2026-11-15): 전체 직렬650개 통과/조건부1개 제외·정적 분석/23Dart 포맷·합성13화면·PC flutter-tester hot reload·정상 APK 빌드/미설치·보호94파일 동일. 상세 결과와 병렬 시험 한계는 [구현 보고](../../UI_UX_SYSTEM_STATUS.md)를 따른다.
