# 승인 UX/UI 5가지 개선 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use checkbox syntax for tracking.

**Goal:** 승인한 블루·화이트를 유지하며 사진 진입·후보 검토·복귀 점검·안내·접근성을 개선한다.
**Architecture:** 기존 StatefulWidget/Navigator/컨트롤러 콜백을 사용한다. 저장·인증·AI 모델/요청 정책·SQLite v9는 수정하지 않는다.
**Tech Stack:** Flutter/Dart, Material 3, 기존 패키지.
**Spec:** 2026-11-01 대화의 UX/UI 검토와 사용자 5가지 적용 승인, PROJECT_CONTEXT.md 10절·NFR-001/004, AGENTS.md, 기존 블루·화이트/사진/묶음/복귀 검토 설계.

## 변경사항 (5줄)
1. 복귀 대상 관리의 작은 높이·큰 글자 배치와 스위치/메뉴 이름을 수정한다.
2. 출발 상단에 사진으로 목록 만들기 바로가기를 두되 아래 사진 영역과 명시적 분석 절차를 유지한다.
3. 후보 수량 확인은 항상 보이게 하고 근거·편집 상세는 접는다.
4. 복귀 검토의 직접 체크를 우선 표시하고 AI 근거는 펼쳐 보게 한다.
5. 후보 없음·분석 대기·쉬운 용어/날짜·비밀번호 보기 등 입력 편의를 정리한다.

## Global Constraints
- 기존 미커밋 변경·UID/ID·모든 체크·복귀 대상/전용·사진·원래/수정 AI·불변 기록 보존.
- DB/의존성/서비스 설정 변경 없음. 자동 AI 요청·실제 메일 전송·사진 품질 시험 없음.
- 수량 기본1·직접 확인·동종/동명 기본 제외·검토 후 일괄 추가·실패 입력 유지 보존.
- 사진 판정·직접 체크 분리. 취소/실패/늦은 응답 경계와 저장 성공 후 UI 반영 유지.
- 사용자 지정 APP_PROJECT26에서 작업한다. work/ux-ui-implementation에 파일별 시작 보존본/해시·로그를 두고 무관한 파일은 수정하지 않는다.
- Android 업데이트/시험 전 DB·사진 보존 확인, 시험 시 별도 DB/--no-uninstall. 앱 제거/초기화 없음.

## Review Focus
- 가로640×320·글자2배·키보드에서 관리창의 닫기와 마지막 항목 접근.
- 긴 목록 아래의 사진으로 상단 바로가기가 실제 이동하는지, 분석이 자동 실행되지 않는지.
- 접힌 후보에서 수량 확인 후 편집하면 재확인을 요구하는지.
- 복귀 근거 펼침/접기가 선택값·기존 체크·실패 후 초안을 바꾸지 않는지.
- 후보 없음/계정 변경/화면 폐기 중 늦은 조회 및 비밀번호 보기 토글이 요청을 만들지 않는지.

## Tasks

### Task 1 — 대상 관리 배치·접근성
- [x] 임시 재현 시험을 test/ux_ui_improvements_test.dart로 옮기고 가로/큰 글자·스위치 이름 시험을 RED 확인.
- [x] return_targets_dialog.dart에서 한 스크롤 안에 설명/목록을 넣고 각 행의 물품·스위치·메뉴를 유연하게 배치한다.
- [x] 관련 UI/반환 상태 시험 GREEN.

### Task 2 — 사진 진입·후보 검토
- [x] bundle_workspace_test.dart와 bundle_widgets_test.dart에 긴 목록 바로가기·접힌 수량 확인 시험을 RED 확인.
- [x] trip_workspace.dart의 상단 버튼은 아래 사진 영역으로 이동만 한다. 사진/분석 콜백과 확인창은 유지한다.
- [x] bundle_widgets.dart에서 수량 확인을 요약 아래에 노출하고 후보가 없을 때 안내한다. 기존 단일 후보는 승인된 직접 수량 편집 정책을 유지한다.
- [x] 편집 후 수량 확인 해제·중복/실패/취소 관련 시험 GREEN.

### Task 3 — 복귀 확인·대기·표현/인증 편의
- [x] return_review_ui_test.dart에 근거 기본 접힘/선택 보존 시험, auth_ui_test.dart에 보기 토글·입력 보존 시험 RED 확인.
- [x] return_review_dialog.dart의 AI 상세를 펼침으로 정리한다. 한 번의 직접 체크 저장과 기존 초안 정책 유지.
- [x] 묶음 대기 상태에 진행 표시·읽기 안내, 내부 용어는 사용자용 문구로 바꾼다. 날짜는 값/시점을 유지하며 줄바꿈을 정리한다.
- [x] auth_page.dart에 두 비밀번호 보기 토글과 보안 기준의 일반 안내를 추가한다. 실제 Firebase 정책 수치/검증은 바꾸지 않는다.
- [x] 관련 UI 시험 GREEN.

### Task 4 — 전체 검증·보존·인계
- [x] 변경 파일 format, flutter analyze, 전체 flutter test. 실제 결과와 조건부 skip 구분.
- [x] 가능한 Android 실제 배치/일반 앱 데이터 유지 업데이트·hot reload/restart, 필요 시 가상 데이터 별도 시험.
- [x] 요청/DB/사진 파일 계층과 무관한 기존 파일의 해시를 비교한다. 보존 결과·미검증을 docs/UX_UI_IMPROVEMENTS_STATUS.md에 기록한다.
- [x] 독립 최종 코드 리뷰 후 중요한 문제만 수정·재검증, PROJECT_CONTEXT/AGENTS/README에 승인 범위와 실제 검증 반영. 커밋/푸시는 이번 범위에서 수행하지 않는다.

## 새로운 제안
없음. 이 계획은 이미 승인한 5가지 개선의 구현 세부사항이다.
