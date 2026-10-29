# 점검 기록 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 기존 여행·준비물·출발/복귀 상태를 보존하면서 점검 시점 저장·조회·삭제를 제공한다.

**Architecture:** 현재 SQLite 연결에 기록 머리말/항목 테이블을 추가하고 당시 값을 복사한다. UID 고정 세션과 공통 mutation 가드를 재사용하며 별도 기록 목록/상세 화면은 현재 점검과 분리한다.

**Tech Stack:** 기존 Flutter/Dart, sqflite, 기본 ChangeNotifier/Navigator. 새 패키지 없음.

**Spec:** `docs/superpowers/specs/2026-10-29-inspection-records-design.md` 0.2.

**실행 상태:** 구현 전 준비 계획. H-03은 사용자 확정이다. 나머지 설계 정책에 따른 기능 구현으로 진행할지 사용자에게 확인한 질문이 대기 중이다. 이 파일 작성만으로 정책을 확정하거나 v4 마이그레이션을 실행하지 않는다.

## Global Constraints

- Flutter/Dart Android 및 현재 복사본/기능 브랜치 사용. 로그인·Firebase 설정 변경 없음.
- SQLite v4는 기록 테이블 2개와 인덱스만 추가. v3 trips/packing_items의 모든 열·값은 유지한다.
- v1→v4·v2→v4·v3→v4와 신규 v4 지원. 업그레이드 중첩 transaction/DB 초기화 금지.
- 기록 단계는 departure/returning. 전체 항목을 복사하되 대상·완료는 당시 단계 기준이며 UI 필터·희망 수량 합과 분리한다.
- H-03: 원본 여행 삭제 후에도 기록은 유지하며 UID별 전체 기록에서 조회/삭제한다.
- 나머지 권장 정책: 불변 복사본, 미완료 저장, 새 저장은 새 기록/같은 요청 재시도는 한 건, 대상 0개 저장 차단, 확인 후 기록만 삭제.
- 사진·AI·복원·동기화 제외. 사용자 자료·인증 정보를 시험이나 로그에 출력하지 않는다.
- Android 시험은 별도 DB와 반드시 --no-uninstall. 실제 앱은 install -r 업데이트, 실제 DB의 모든 원본 값·두 체크·복귀 대상/전용 플래그 전후 비교.

## Review Focus

- 같은 요청 키의 재시도·다른 여행/단계 재사용과 커밋 후 성공 응답 유실에서 중복·다른 내용 기록이 생기지 않는가.
- 삭제된 여행의 기록·동명 새 여행·다른 UID에서 과거 자료가 혼합되거나 접근 불능이 되지 않는가.
- 페이지 경계의 같은 시각 기록·필터 교체·늦은 조회·삭제 후 응답이 누락/부활을 만들지 않는가.
- 미완료 필터·복귀 제외·복귀 전용·대상 0개에서 저장 내용과 진행률이 원본 집합과 일치하는가.
- 자식 삽입 실패·DDL 중간 실패·삭제 실패가 현재 자료 또는 부분 기록을 남기지 않는가.

## File Structure / Interfaces

- `lib/features/records/inspection_record.dart`: 불변 요약/상세/커서/페이지 모델. 항목 값은 기존 PackingItem의 불변 복사값으로 보유하거나 전용 불변 타입 사용.
- `lib/features/trips/trip_repository.dart`: 기존 interface 및 SQLite v4 마이그레이션·기록 소유권/transaction. 파일이 커지면 동일 연결을 받는 기록 저장 helper로 분리하되 연결 수명은 기존 저장소가 소유.
- `lib/features/records/record_controller.dart`: UID 고정 session을 받는 목록 조회/페이지·단계 필터·저장/삭제 상태.
- `lib/features/records/record_pages.dart`: 목록/읽기 전용 상세/확인·오류 UI.
- `lib/features/records/save_record_dialog.dart`: 단계·UID·tripId·requestKey가 한 시도에 고정된 저장 안내/재시도.
- `lib/features/trips/trip_workspace.dart`: 전체/여행별 기록 진입, 단계별 저장 버튼·저장 성공 안내, 여행 삭제 기록 보존 문구.
- `test/inspection_record_repository_test.dart`, `test/record_controller_test.dart`, `test/record_ui_test.dart`, `integration_test/inspection_record_test.dart`: 기능/경계 시험.
- `test/support/delegating_repository.dart`와 기존 TripRepository fake: 신규 interface 대응. 실제 저장소 위임으로 기존 회귀 동작 유지.

공통 계약(실제 명칭 변경 시 소비자/시험을 함께 수정):

- `saveInspectionRecord(String ownerId, int tripId, ChecklistStage stage, String requestKey) -> Future<InspectionRecordDetail>`
- `listInspectionRecords(String ownerId, {int? tripId, ChecklistStage? stage, RecordCursor? cursor, int limit = 30}) -> Future<RecordPage>`
- `getInspectionRecord(String ownerId, int recordId) -> Future<InspectionRecordDetail>`
- `deleteInspectionRecord(String ownerId, int recordId) -> Future<void>`
- `InspectionRecordSummary`: id/sourceTripId/tripName/stage/savedAtUtcMs/savedOffsetMinutes/totalItemCount/targetCount/completedCount/sourceTripExists.
- `InspectionRecordDetail`: summary + 불변 items. 대상/완료는 기록 단계·복사된 플래그로만 파생.
- `RecordCursor`: savedAtUtcMs/id. `RecordPage`: summaries/nextCursor?.

### Task 1: 기록 저장소·v4 보존

**Files:** 기록 모델·TripRepository/SqliteTripRepository, 위임 fake, 저장소 시험 및 v3 fixture.

**Interfaces:** 공통 계약 4개를 생산한다. 신규/업그레이드 create-schema helper를 공유하고 기존 API를 유지한다.

- [ ] 실패 시험 작성: v3 파일의 두 체크·제외·전용·이름/수량/메모/ID/UID를 캡처하고 v4 open 후 전부 동일, 기록 0건. v1/v2 경로·v4 재연결도 확인.
- [ ] 실패 시험 작성: 출발1/2·복귀2/3 등 손으로 계산한 fixture의 저장 집계·모든 복사 항목을 단정. 원본 편집·삭제 후 기록 값 동일, 여행 삭제 후 본인 기록 접근/개별 삭제 가능.
- [ ] 실패 시험 작성: 같은 키 재시도 id 동일/행1, 다른 키 새 id/행2, 같은 키 다른 trip/stage 거절. 다른 UID·없는 여행·대상0개 차단.
- [ ] 실패 시험 작성: 자식 삽입 실패 후 머리말·자식0, 부모 삭제 실패 후 자식 보존, DDL 부분 실패 버전/원본 값 롤백, 기록 삭제 전후 원본 전체 동일.
- [ ] 실패 시험 작성: 시각 동률 31개 이상을 limit30으로 읽을 때 ID 내림차순·페이지 중복/누락 없음, UID·여행·단계 필터 분리.
- [ ] 실행: `flutter test --no-pub test/inspection_record_repository_test.dart`. Expected: 새 기록 API/v4 미구현으로 실패.
- [ ] 구현: 원자적 DB 원본 복사, owner/requestKey 기존 기록 조회·요청 대응 확인, 양의 대상 수 검증, 완전한 committed 객체 반환. 헤더/항목 합계 불일치는 읽기 오류. source trip/item은 이력값이며 FK를 연결하지 않음.
- [ ] 실행: 기록·기존 저장소 시험. Expected: 모두 통과, v1/v2/v3 원본 보존.
- [ ] 관련 변경 로컬 커밋.

### Task 2: 세션·기록 상태

**Files:** record_controller.dart, save_record_dialog 관련 상태, trip_detail_controller.dart 필요 최소 확장, 상태 시험.

**Interfaces:** Task1 API를 소비하며 load/loadMore/changeStage/delete와 detail 읽기 세대 보호를 생산한다. 기존 TripController.mutate의 UID 고정·동시 쓰기 가드를 유지한다.

- [ ] 실패 시험: 필터/페이지 조회 교체의 이전 응답 무시, 조회 실패 기존 목록 유지, loadMore 중복 방지.
- [ ] 실패 시험: 저장/삭제 pending 동안 중복·다른 mutation 거절, 실패 원래 값 유지, 계정 dispose 후 늦은 결과 미반영.
- [ ] 실패 시험: 성공한 저장/삭제가 후속 목록 읽기 실패로 실패가 되지 않음, 삭제 후 늦은 상세가 부활하지 않음.
- [ ] 실행: `flutter test --no-pub test/record_controller_test.dart`. Expected: 새 기록 상태 미구현 실패.
- [ ] 구현: 기록 목록 세대/필터/커서, 같은 저장창 시도의 표준 Dart 난수 requestKey 재사용, 성공 후 결과 ID 사용. Trip 요약·현재 items를 기록 값으로 덮지 않음.
- [ ] 실행: 기록/기존 상태 시험. Expected: 모두 통과.
- [ ] 관련 변경 로컬 커밋.

### Task 3: 저장·목록·상세·삭제 화면

**Files:** record_pages.dart, save_record_dialog.dart, trip_workspace.dart, UI 시험.

**Interfaces:** Task1/2의 불변 결과·session 공통 mutation·조회 세대를 소비한다. record 목록/상세는 session 내부 Navigator 아래 둔다.

- [ ] 실패 시험: 미완료 필터에서 기록 저장해도 전체 대상 저장, 미완료 안내·취소·저장, 0대상 비활성화.
- [ ] 실패 시험: 전체/여행별 기록 진입·단계 필터·더 읽기·상세 당시 여행명/체크/대상외 읽기 전용 표시.
- [ ] 실패 시험: 물품 편집/여행 삭제 후 기록 원본 유지·삭제된 여행 표시·동명 여행 분리, 기록 삭제 취소/실패/재시도·원본 두 체크 보존.
- [ ] 실패 시험: 저장/삭제 pending 뒤로 가기·단계 전환·연속 탭·계정 전환 보호. 작은 Android 화면/큰 글자/스크롤에서 버튼·필드 겹침 없음.
- [ ] 실행: `flutter test --no-pub test/record_ui_test.dart`. Expected: 기록 UI 미구현 실패.
- [ ] 구현: 긴 요약/미완료 목록 스크롤, 현재 단계 저장 버튼, 읽기 전용 과거 상태·분석 미포함 안내, 기록 단독 삭제 확인. 기존 준비물 FAB/출발복귀 탭 유지.
- [ ] 실행: 전체 `flutter test --no-pub` 및 `flutter analyze --no-pub`. Expected: 기존 53개+신규 모두 통과/분석 문제 없음.
- [ ] 관련 변경 로컬 커밋.

### Task 4: Android 보존·최종 검토·문서

- [ ] 실제 앱 DB 보존본 생성·전체 trips/packing_items 값 해시 기록. 시험 데이터는 별도 DB로 제한.
- [ ] 네이티브 v3→v4·기록 저장/재연결·여행 삭제 후 기록 유지·기록 단독 삭제 및 UI 시험 작성.
- [ ] 실행: `flutter test integration_test/inspection_record_test.dart --no-pub --no-uninstall --device-id=<Android기기ID>`. Expected: 네이티브 DB·UI 통과, 실제 DB와 분리.
- [ ] 일반 Firebase 설정 main debug APK build/install -r/run. Expected: 빌드·업데이트·실행 성공. 실제 DB 원본 전체와 두 체크/대상/전용 플래그 해시 동일, 버전만4.
- [ ] 새 문맥의 읽기 전용 최종 검토 1회. 발견된 실제 결함은 재현 실패 시험→수정→전체 시험으로 확인. 원격 push/merge 없음.
- [ ] PROJECT_CONTEXT/AGENTS/README/설계안의 승인·구현·미검증 범위를 구분해 갱신하고 별도 검증 보고 저장.
- [ ] 로컬 커밋·작업 폴더 보존. 실제 사용자 DB 보존본은 Git 제외 work에 남김.
