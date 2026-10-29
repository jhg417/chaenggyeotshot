# 복귀 점검 구현 계획

Spec: `docs/superpowers/specs/2026-10-29-return-checklist-design.md` — 사용자 승인.
Goal: 기존 v2 자료·출발 체크를 보존하고 독립 복귀 체크, 복귀 대상 관리, 복귀 전용 추가를 제공한다.

## 제약·인터페이스

- SQLite v3는 return_checked=0, return_target=1, is_return_only=0 열 추가. v1→v3, v2→v3, 신규 v3를 지원하며 삭제·초기화하지 않는다.
- 최초 복귀 미완료, 재진입·제외/재포함은 저장 체크 유지. 편집은 두 체크를 유지한다.
- Trip.itemCount=전체 저장 행, completedCount=출발 완료. departureItemCount/returnItemCount/returnCompletedCount 추가. 화면 단계에 따라 루트 요약을 바꾸지 않는다.
- addReturnItem, setReturnChecked, setReturnTarget 추가. 기존 메서드는 유지하되 단계 적격성·UID·trip/item ID를 검증한다.
- 상세는 전체 항목 집합에서 단계별 대상·필터·진행률을 파생한다. 저장 중 단계 전환을 차단하며 요청 시점의 단계를 캡처한다.
- Android는 반드시 --no-uninstall, 별도 시험 DB. 실제 앱은 install -r 업데이트만 사용. 기존 DB·출발 체크를 전후 비교하고 인증 설정은 변경하지 않는다.

## Review Focus

- v1/v2 파일·UID·ID·출발 체크 보존, 부분 DDL 실패 롤백.
- 복귀 전용·제외 항목의 단계 적격성과 UID/다른 여행 ID 차단.
- 전체·출발·복귀 집계와 편집/삭제/필터/단계 전환 일관성.
- 지연·실패·중복·계정 교체·늦은 조회에서 두 단계 상태 오염 여부.
- 제외 복귀 전용 항목의 발견·재포함·수정·삭제 경로.

### Task 1 저장소·모델
Files: trip_models.dart, trip_repository.dart, return_repository_test.dart, legacy fixture helper.
- [x] v2 출발 완료 보존·재연결·두 체크 독립·대상/전용 조건·소유권·삭제·업그레이드 롤백 실패 시험 작성/실행.
- [x] v3 마이그레이션과 committed-record 반환 구현.
- [x] 저장소 전체 시험. Expected: 기존 포함 green.

### Task 2 상태
Files: trip_detail_controller.dart, trip_controller.dart, return_controller_test.dart, test boundary adapters.
- [x] 단계 전환·재진입·필터·독립 요약·pending/failure/stale read·계정 교체 실패 시험.
- [x] 단계별 뷰와 공통 mutation guard 확장; 저장 후 상태 확정.
- [x] 컨트롤러·저장소 시험. Expected: green.

### Task 3 UI
Files: trip_workspace.dart, return_targets_dialog.dart, registration_dialog.dart, return_ui_test.dart.
- [x] 전환·출발 참고·구입품·대상 관리/재포함/편집/삭제·실패/뒤로 가기 시험을 먼저 실행.
- [x] 복귀 UI·문구·관리창, 단계별 완료/빈 목록 상태 구현.
- [x] 전체 unit/widget·정적 분석. Expected: all pass/no issues.

### Task 4 Android·문서·최종 검토
- [x] 사용자 DB를 로컬 보존하고 원본 열+출발 체크의 해시 기록. 시험은 별도 파일과 --no-uninstall 사용.
- [x] 네이티브 v2 업그레이드·재연결·복귀 UI 시험, 실제 main APK build/install -r/run 및 원본 값 전후 비교.
- [x] PROJECT_CONTEXT/AGENTS/README/검증 보고서 갱신; 아직 미구현인 AI/기록은 구분.
- [x] fresh read-only final reviewer, 필요한 회귀 수정 후 최종 검증·로컬 커밋. 원격 push/merge 없음.

승인한 설계를 현재 복사본에서 직접 구현한다. 계획 재승인으로 작업을 중단하지 않는다.
