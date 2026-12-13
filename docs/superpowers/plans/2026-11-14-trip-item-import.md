# 이전 여행 준비물 가져오기 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task.

사용자가 2026-11-14에 [v0.1 권장안](../specs/2026-11-14-trip-item-import-design.md)을 구현 승인했다. 기존 작업 폴더의 미커밋 UI·로고 변경을 기반으로 진행한다.

## 목표와 경계

여행 생성에서 원본 준비물을 고르고 이름·수량·메모를 새 일반 준비물로 원자 생성한다. 출발·복귀 체크 false, 복귀 대상 true, 전용 false다. SQLite v11은 기존 v10 자료를 보존하고 확인 테이블 1개를 추가한다. 실제 AI·사진 품질·실물 기기 시험은 보류한다.

작업 기록과 기존 파일 보존본은 Git 제외 경로 `work/trip-import-implementation-2026-11-14/`에 둔다. 승인된 구현과 PC 검증까지 이어가며 Git 커밋·푸시는 별도 요청 범위다.

## 공통 인터페이스

아래 이름은 신규 파일에서 사용하며 기존 TripRepository 호출은 보존한다.

- `TripImportSource({required Trip trip, required List<PackingItem> items})`는 원본 전체의 불변 스냅샷이다.
- `TripImportRequest({required String ownerId, required String requestId, required String name, required int sourceTripId, required List<PackingItem> selectedItems})`는 선택을 고정하고 원본 ID 순서로 보관한다. `String get payload`는 정규화된 여행 이름·원본 여행 ID·선택 원본 ID/이름/수량/메모의 직렬화 값이다.
- `TripImportReceipt.saved(Trip trip)`와 `TripImportReceipt.deleted()`는 `Trip? trip`과 `bool get isDeleted`로 결과를 제공한다.
- `TripImportStaleException`은 기존 `RegistrationException`을 확장해 원본 재검토가 필요함을 구별한다.
- 별도 `TripImportRepository`는 `prepareTripImport(String ownerId, int tripId)`, `findTripImport(TripImportRequest request, {required bool Function() isCurrent})`, `createTripFromImport(TripImportRequest request, {required bool Function() isCurrent})`를 제공한다. 반환은 각각 `Future<TripImportSource>`, `Future<TripImportReceipt?>`, `Future<TripImportReceipt>`다.

## 집중 검토할 조건

1. 커밋 응답 유실 후 원본이 사라져도 확인 행을 먼저 읽어 같은 여행만 반환한다.
2. 생성 여행 삭제 후 같은 요청은 삭제 상태이며 보관 payload가 제거된다.
3. 원본 체크·선택 밖 변화는 허용하고 선택한 세 값 변화는 재검토한다.
4. A→B→A 인증 변경과 늦은 창 응답은 새 세션의 입력·화면을 바꾸지 않는다.
5. 사진·원래/수정 판정·기록과 v10 데이터는 새 여행과 독립적으로 보존한다.

## 작업 1 — 저장과 v11 마이그레이션

- [x] 모델·별도 인터페이스와 `_TripImportStore`를 `lib/features/trips/trip_import_models.dart`, `trip_import_repository.dart`, `trip_import_store.dart`에 추가한다.
- [x] `SqliteTripRepository`에 인터페이스와 `_run` 경계를 연결하고, 원자 저장·확인 우선 조회·동일 요청 유일성·삭제 tombstone을 구현한다.
- [x] `storage_database.dart`·`storage_schema_contract.dart`·버전 검사/초기 생성/순차 업그레이드를 v11로 맞춘다. 확인 행의 저장 구조·UID·payload도 복구 검사에 포함한다.
- [x] `test/trip_import_repository_test.dart`에서 선택값/중복/20개 초과·타 UID·소스 변화·동시 제출·삭제/재시도·중간 실패 롤백을 먼저 재현하고 통과시킨다.
- [x] `test/trip_import_migration_test.dart`에서 v10의 값/DDL/시퀀스·원본 합성 파일을 비교하고 v11 추가 실패 롤백을 확인한다. 구형 버전 회귀의 기대 최신 버전만 갱신한다.

실행 명령은 기존 Flutter 래퍼로 관련 저장·마이그레이션 시험을 실행한다. 대상은 별도 시험 DB와 합성 파일이다.

## 작업 2 — 새 여행 입력과 준비물 선택

- [x] `TripController`에 `canImportTrips`, `listImportTrips()`, `prepareTripImport(int tripId)`, `createTripFromImport(request, {required isCurrent})`, `findTripImport(request, {required isCurrent})`를 연결한다. 반환 타입은 공통 인터페이스와 같다.
- [x] `TripCreateDialog({required TripController controller, required Future<void> Function() onResumeStorage, bool Function()? isSessionCurrent})`와 선택 위젯을 `trip_create_dialog.dart`, `trip_import_picker.dart`에 만든다. 새 여행 저장 성공 시 내부 Navigator에 `Trip`을 반환한다.
- [x] 원본 여행은 ID 역순, 항목은 전체 ID 순서다. 행 단위 세 값 복사·처음 미선택·동명 구별·전용 안내·초안 취소 보존·원본 재조회 정책을 적용한다.
- [x] `_TripsPageState._create`에서 저장 성공 후 기존 `_openTrip`으로 연결한다. 가져오기를 지원하지 않는 기존 저장소 호출과 빈 여행 생성은 기존 RegistrationDialog 경로도 유지한다.
- [x] `test/trip_import_ui_test.dart`에서 실제 앱 진입·선택·생성·뒤로·실패/결과 확인·재조회·320px/200%/키보드·인증 세대 변경을 검증한다.

가져오기 없는 생성은 기존 이름 입력 키 `trip-name`과 ‘저장’ 행동을 보존한다. 사용자 문구와 레이아웃은 기존 테마를 사용한다.

## 작업 3 — 통합·회귀·문서

- [x] 변경한 Dart 파일 포맷, 프로젝트 정적 분석과 전체 PC Flutter 시험을 수행한다.
- [x] 기존 설정을 사용한 Android debug APK를 PC에서 빌드한다. 합성 자료로 새 생성/선택 화면을 렌더하고 Flutter 호스트 실행과 hot reload를 확인한다.
- [x] 관련 변경을 독립적으로 리뷰하고 실제 실패를 수정한 뒤 영향 범위만 재검증한다.
- [x] PROJECT_CONTEXT·AGENTS의 현행 기준을 v11로 갱신하고 과거 이력을 보존한다. 설계에 승인·구현 상태를 덧붙이고 `docs/TRIP_ITEM_IMPORT_STATUS.md`에 실제 명령·결과·보존/미검증 범위를 기록한다.

문서의 변경사항과 추가 제안은 각각 5줄 이내로 요약한다. 새 패키지·AI 호출·휴대전화 설치는 이 구현의 의존 조건이 아니다.
