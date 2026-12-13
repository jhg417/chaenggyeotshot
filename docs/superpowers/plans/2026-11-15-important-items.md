# 중요 물품 표시 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 공유 별표를 저장하고 현재 단계의 미완료 중요 물품만 먼저 표시한다.
**Architecture:** PackingItem의 독립 bool, 기존 repository/controller 저장 경계와 표시용 목록을 사용한다. 별표는 AI 맥락·직접 체크·기록에 포함하지 않는다.
**Tech Stack:** 기존 Flutter/Dart·Navigator·SQLite·Firebase Authentication. 새 패키지 없음.
**Spec:** [승인 v0.1](../specs/2026-11-15-important-items-design.md). 2026-11-15 사용자 권장안 전체 구현 승인.

## 변경사항

1. 준비물 행에 체크와 독립된 별표 버튼을 연결한다.
2. 현재 단계의 중요·미완료만 우선 표시하고 원본 ID 순서는 유지한다.
3. v12 열·기본값·구조/자료 검사와 구형 기록 읽기를 함께 갱신한다.
4. 별표 저장/확인/재시도와 UID·화면 수명 경계를 검증한다.
5. 기존 자료·사진·판정·가져오기·기록의 PC 회귀를 수행한다.

## Global Constraints

- 중요 속성은 출발/복귀 공유, 새 항목/가져오기 false. 이름·수량·메모/대상 변경 시 유지.
- 별표/순서는 저장 성공 후 반영. 미확인 결과는 재조회 후 같은 원하는 bool로만 재시도.
- SQLite v12 앱31테이블, packing_items에 is_important INTEGER NOT NULL DEFAULT 0 CHECK(is_important IN (0,1))만 추가.
- 기존 ID/UID/기존 열·사진·두 체크·불변 기록format0~3·분석schema1~3 보존. DB 초기화/앱 제거/자동 복원 금지.
- 분석1024/미리보기2048·모델/프롬프트·블루/화이트 유지. 실물/실제AI/사진 품질 시험 보류.
- 현재 미커밋 변경이 포함된 기능 브랜치에서 파일별 시작 보존본과 비교한다. 새 worktree로 기존 미커밋 구현을 누락하지 않는다. 커밋/푸시는 이번 범위 밖.
- 이번 검증은 PC·별도 시험 DB·합성 입력만 사용한다. 에뮬레이터/실물의 사용자 자료를 수정하지 않는다.

## Review Focus

- 저장 결과 불명 후 반대 값이나 자동 toggle로 사용자 의도를 뒤집지 않는다.
- 임시 화면 덮임·폐기·A→B→A에서 오래된 저장/조회가 새 화면에 반영되지 않는다.
- 별표로 행이 이동해도 펼친 사진 상세와 동명 번호는 같은 ID에 남는다.
- 기록/복귀 초안 fingerprint에서 중요 열만 제외하고 실제 속성/사진/판정 변경 감지는 유지한다.
- 구형 v11 전체 값을 비교할 때 새 열 추가를 제외한 보존을 검사하고 잘못된 현재 열은 숨기지 않는다.

## Task 1: 저장·마이그레이션·사진/기록 계약

**Files:** trip_models.dart, trip_repository.dart, storage_database.dart, storage_schema_contract.dart, inspection_record_store.dart, record_evidence_store.dart, bundle_record_store.dart, return_review_store.dart; test/important_item_repository_test.dart·important_item_migration_test.dart 및 기존 마이그레이션 시험.
**Interfaces:** PackingItem.isImportant=false; TripRepository.setImportant(ownerId,tripId,itemId,bool,{required bool Function() isCurrent}) → Future<PackingItem>.

- [x] 별표 쓰기·소유권·폐기 guard·재연결·기록 미포함/순서·복귀 fingerprint·v11 보존/롤백의 실패 시험을 작성·실행한다.
- [x] 현재 bool은 엄격 읽기, 기록 읽기는 명시적 미기록 경로로 분리한다. 별표 열만 UPDATE하고 트랜잭션 진입/커밋 전 guard를 확인한다.
- [x] v12 신규 생성/순차 업그레이드/구조 계약을 갱신하고 사진·기록 fingerprint에서 중요 열만 제외한다.
- [x] 관련 시험과 구형 마이그레이션 보존 비교를 통과시킨다.

## Task 2: controller·정렬·결과 확인

**Files:** trip_detail_controller.dart, test/important_item_controller_test.dart, test/support/delegating_repository.dart, 필요한 테스트 fake.
**Interfaces:** setImportant(int,bool), retryImportant(int), 중요 저장 오류/미확인 상태; visibleItems는 중요&&단계 미완료의 안정 분할이다.

- [x] 단계/필터/대상·독립 체크·저장 대기/실패·커밋 후 응답 유실·UID 폐기/늦은 응답을 실제 저장소/제어된 지연으로 시험한다.
- [x] 원하는 bool 초안을 보존하고 미확인 결과를 먼저 재조회한다. 반환 행을 같은 ID에만 적용하며 기존 복귀 초안을 무효화하지 않는다.
- [x] 원본 items/targetItems는 건드리지 않고 visibleItems의 복사본만 그룹별 원래 ID 순으로 표시한다.
- [x] 관련 controller·인증·저장 보호 시험을 통과시킨다.

## Task 3: 별표 UI·행 수명·접근성

**Files:** checklist_widgets.dart, trip_workspace.dart, test/important_item_ui_test.dart 및 관련 화면 시험.
**Interfaces:** ChecklistItemTile.onImportanceChanged/중요 저장 상태, 의미 있는 별표 액션·48dp; 목록 바깥 행 ValueKey(item.id).

- [x] 별표와 직접 체크 탭 독립·성공 후 정렬·실패 재시도·320px/200%·기존 사진 상세 ID 보존 시험을 먼저 작성한다.
- [x] 기존 파랑/빈별·채운별과 행동 레이블을 사용한다. 작은 폭에서는 보조 버튼을 아래 배치하고 오류/미확인 안내를 접힘 밖에 둔다.
- [x] 슬리버 행 키와 findChildIndexCallback을 연결해 사진 펼침 상태를 보존한다.
- [x] 합성 Flutter 화면을 렌더해 확인하고, 호스트 실행은 --device-id=flutter-tester의 실제 app.start 대상 일치를 검사한다.

## Task 4: 통합 검증·기준 문서

**Files:** PROJECT_CONTEXT.md, AGENTS.md, docs/IMPORTANT_ITEMS_STATUS.md.

- [x] 승인 사실과 FR-031/BR-041/AC-112~116·v12 경계를 기준 문서에 반영한다. 과거 이력은 유지한다.
- [x] 변경 Dart 포맷·관련 시험·전체 flutter test·정적 분석·정상 진입점 Android APK 빌드를 수행한다.
- [x] 독립 최종 리뷰에서 중요한 지적이 있으면 실패 재현→최소 수정→관련 검증을 한다.
- [x] 시작 보존본과 변경 범위를 비교하고 실제 명령/결과·미검증과 보류를 보고한다. 기기에 설치하거나 실제 AI 호출하지 않는다.
