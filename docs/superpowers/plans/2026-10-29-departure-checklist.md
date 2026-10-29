# 출발 체크리스트 구현 계획

Spec: `docs/superpowers/specs/2026-10-29-departure-checklist-design.md` (0.3 사용자 승인)
Goal: 기존 SQLite 자료를 유지하며 여행·물품 수정/삭제와 출발 체크·해제·진행률·필터·자동 저장을 제공한다.

## 확정 제약

- 사용자가 설계를 승인하고 구현을 요청했다. 이름·수량·메모 수정은 체크를 유지한다.
- 여행 삭제 확인 후 자식 준비물·체크도 한 트랜잭션에서 삭제한다.
- 체크는 실제 저장 성공 후 화면에 반영한다. 의도적인 지연이나 서버 요청을 넣지 않는다.
- DB v1→v2는 열 추가만 수행한다. 실제 사용자 DB를 지우거나 앱을 제거하지 않는다.
- Flutter 기본 상태·Navigator, UID 고정 세션과 기존 인증 유지. 복귀·AI·기록은 후속 범위다.

## Review Focus

- v1 파일·ID·메모·수량·UID 보존과 업그레이드 실패 롤백.
- 여행/물품 삭제 원자성 및 다른 UID·여행 ID 접근 차단.
- 이름/수량/메모 변경과 필터에서의 체크·해제 이후 전체 기준 진행률.
- 저장 실패·중복 클릭·시스템 뒤로 가기·계정 변경과 늦은 조회 결과.
- 쓰기 성공 후 추가 조회 실패를 쓰기 실패로 오안내하거나 재제출하는 경로.

### Task 1: SQLite v2와 CRUD/체크 경계
Files: trip_models.dart, trip_repository.dart, test/checklist_repository_test.dart, test/support/legacy_database.dart.
Interfaces: Trip.completedCount, PackingItem.departureChecked; updateTrip/deleteTrip/updateItem/deleteItem/setDepartureChecked. 기존 ownerId 기반 인자 순서 유지.
- [x] 실제 v1 파일 보존·재연결·롤백, 체크 보존, 소유권/ID 경계, 삭제 원자성의 실패 시험 작성·실행.
- [x] additive migration, 트랜잭션과 반환값 구현.
- [x] 저장소 시험 전체 실행. Expected: 기존 시험 포함 모두 통과.

### Task 2: 세션·상세 상태
Files: trip_controller.dart, trip_detail_controller.dart, test/checklist_controller_test.dart, 기존 테스트 경계 어댑터.
Interfaces: 세션 공통 mutation guard, root summary sync; 상세는 전체 목록에서 progress/filter를 계산. 쓰기 응답으로 상태 확정하며 별도 refresh 성공을 요구하지 않음.
- [x] 지연/실패 쓰기, 중복 요청, 폐기 세션, 오래된 조회, 이름·수량 변경 체크 유지의 실패 시험 작성·실행.
- [x] root/detail 상태·오류·mutating 및 세션 폐기 처리 구현.
- [x] 컨트롤러·저장소 시험 실행. Expected: 모두 통과.

### Task 3: 사용자 화면
Files: trip_workspace.dart, registration_dialog.dart, confirmation_dialog.dart, test/checklist_ui_test.dart, 기존 auth_ui_test.dart.
Interfaces: 모든 메뉴·입력창은 세션 Navigator 안에 위치. 뒤로 가기는 maybePop/PopScope, 수정창은 초기값 보존.
- [x] 수정/삭제 확인·취소·실패, 체크 저장 전/후, 진행률·미완료 필터, 뒤로 가기·계정 교체 UI 실패 시험 작성·실행.
- [x] 목록/상세 메뉴·체크·진행률·필터·편집·삭제 및 pending/error 표시 구현.
- [x] 전체 unit/widget suite 및 analyze. Expected: 모두 통과/문제 없음.

### Task 4: Android·문서·검토
Files: integration_test/checklist_storage_test.dart, README.md, PROJECT_CONTEXT.md, AGENTS.md, docs/IMPLEMENTATION_STATUS.md.
- [x] 독립된 시험 DB로 Android 네이티브 v1 업그레이드·재연결·CRUD 시험. 실제 체크 쓰기 소요시간 기록.
- [x] 사용자 데이터가 유지되는 APK 업데이트·실행 확인. 기존 Firebase 옵션 사용.
- [x] 기능/스키마/검증 상태 문서 갱신. Expected: 미구현 복귀/AI/기록과 구분.
- [x] Fresh final code review, important findings RED→GREEN, final tests/analyze/build.

실행: 현재 승인된 복사본에서 직접 구현. 원격 push·병합은 범위 밖. 계획 자체의 재승인 질문 없이 승인된 설계를 끝까지 구현한다.
