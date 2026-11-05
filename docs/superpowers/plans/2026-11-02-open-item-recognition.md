# 자유 품목 발견·목록 대조 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development. 기존 미커밋 변경을 보존하고 아래 작업을 검증까지 계속한다.

**Goal:** 고정 6종 없이 출발 후보를 만들고 같은 여행 목록의 ID로 복귀 대조한다.
**Architecture:** 기존 단일/묶음 사진 및 공통 coordinator 잠금을 재사용하고 schema3 분석·v10 저장·format3 기록만 추가한다. 구형 enum/스키마/기록 읽기는 유지한다.
**Tech Stack:** 기존 Flutter/Dart, Firebase AI Logic/Auth, SQLite, 기본 상태 관리/Navigator. 새 패키지 없음.
**Spec:** ../specs/2026-11-02-open-item-recognition-design.md (사용자 구현 승인 2026-11-02)

## 변경사항 (5줄 이내)
1. 출발은 자유 이름 후보를 검토한 뒤 일괄 등록한다.
2. 복귀는 사용자 확인 대조 이름과 임시 요청 키를 실제 항목 ID에 연결한다.
3. 중복/수량 직접 확인·직접 체크 독립과 기존 블루·화이트 배치를 유지한다.
4. SQLite v10 새 8테이블과 독립 사진을 포함한 format3 기록을 추가한다.
5. 과거 데이터·판정·사진·기록은 읽기 호환을 유지하고 재작성하지 않는다.

## 제안 (5줄 이내)
1. 이번에는 새 제안을 추가하지 않고 승인된 v0.1 범위를 구현한다.
2. 실제 사진 품질·속도 시험은 계속 보류한다.

## Global Constraints

- 사진 1~3장, 파생1536px/필요시1024, 장당4MiB/합12MiB, SDK1회, 40초, 6144token, 응답32KiB, 근거120자.
- 출발 최대20후보, 복귀 선택 최대20항목, 대조 이름80/힌트160 Unicode 코드포인트·전송16KiB.
- UID/사진/대조 revision/단계 맥락·동명 그룹을 게시 직전 확인. 실패/취소는 기존 성공/입력 유지.
- 자동 체크 금지, 저장 성공 후 UI 반영, 저장만 재시도는 SDK0회, 기존23테이블의 값/DDL/인덱스/시퀀스 보존.
- 실제 AI/메일 호출0회·사진 품질 시험 보류. 통합 시험은 별도DB/--no-uninstall. 앱 제거/데이터 초기화 금지.
- 기존 작업 폴더/feature 브랜치를 유지한다. 변경 전 사본/해시를 work/open-item-implementation에 보관. 커밋/푸시 없음.

## Review Focus

- 전체 복귀 대상의 동명 그룹 변화는 선택 밖 결과도 오래된 상태로 만들고 되돌려도 자동 부활하지 않는가.
- 구형 단일 사진/빈 묶음/새 묶음 사이에서 사진·원본·수정 출처가 섞이지 않는가.
- UID A→B→A, 취소, 사진/대조 변경 중 늦은 응답·저장 재시도가 현재 상태를 덮어쓰지 않는가.
- 새 기록은 구형/새 분석/오래된 참고값의 실제 출처와 독립 사진을 보존하는가.
- 새 테이블 추가 실패·파일 복사 실패·참조 조회 실패에 기존 자료와 파일을 보존하는가.

### Task 1: 자유 응답 모델·Firebase 연결

**Files:** 새 lib/features/open_items/open_models.dart, open_gateway.dart; 기존 firebase_analysis_gateway.dart; test/open_models_test.dart, open_gateway_test.dart.
**Interfaces:** OpenAnalysisGateway.analyzeOpen(ownerId, purpose, subjects, images) → OpenAnalysisResponse. BundlePurpose/BundlePhotoSet·AnalysisVerdict/AnalysisFinding·AnalysisRunState 재사용. OpenProfile/Subject/Request/Result/Overview/Review/Choice를 Task2와 합의하고 인터페이스를 먼저 work/open-item-implementation/api.md에 기록한다.

- [x] 구조화된 자유 발견·대상별 완전행렬/이름·중복·크기/잘림 실패 시험을 먼저 실패시킨다.
- [x] schema3 parser, 순수 종합/동명 판정, JSON 직렬화된 요청과 기존 모델/MINIMAL SDK 호출을 구현한다.
- [x] 모의 gateway 시험/포맷/관련 회귀를 실행한다. 실제 AI 호출은 하지 않는다.

### Task 2: v10 저장·대조 revision·원자 후보 등록

**Files:** 새 open_repository.dart, open_store.dart; trip_repository.dart의 import/part/위임/마이그레이션/명시적 변경 hooks; test/open_repository_test.dart, open_migration_test.dart.
**Interfaces:** OpenRepository가 profile 목록/저장, begin/publish/finish/interrupt/overview, review/apply, override를 제공한다. 모델은 Task1과 합의. Task3이 같은 library의 _OpenStore를 사용해 snapshot을 읽을 수 있게 한다.

- [x] 별도 시험 DB로 v9 전체23테이블 보존·자유 후보 원자 추가·UID·중복/수량·idempotency·동명 맥락·선택 밖 이전결과 시험을 먼저 실패시킨다.
- [x] 새8테이블 중 분석5테이블과 기록3테이블 DDL(기록 담당과 합의)을 추가한다. 기존23테이블 변경/소급 변환 금지.
- [x] 직접 체크/수량/메모는 revision 무관, 대상/대조/동명 그룹 변동만 단계별 무효화하며 현재 원본/수정은 보존한다.
- [x] 관련 시험/마이그레이션 시험·포맷을 실행한다.

### Task 3: format3 독립 기록·파일 보호

**Files:** 새 open_record_store.dart; 기존 record_evidence_models/repository/store/coordinator/widgets, bundle_record_store.dart, inspection_record_store.dart, record_pages.dart의 최소 연결; test/open_record_test.dart 등.
**Interfaces:** Task1/2 OpenOverview/Result의 불변 snapshot을 RecordEvidenceDraft에 포함하고 format3 family로 저장. 기록3테이블 DDL은 Task2와 공유한다. SqliteTripRepository import/part/위임은 Task2만 편집한다.

- [x] 혼합 구형/자유/오래된 판정 snapshot, 독립사진·삭제·UID·저장 실패/참조 보호 시험을 먼저 실패시킨다.
- [x] 기존 사진 복사/lease/원자 저장 경로에 새 family를 연결한다. live 삭제가 기록으로 전파되지 않게 한다.
- [x] 구형0/1/2 기록 회귀와 새3 보존 시험을 실행한다.

### Task 4: 공통 coordinator·기존 UI 연결

**Files:** bundle_coordinator.dart, bundle_widgets.dart, trip_workspace.dart, return_review_models/store/dialog.dart, bootstrap.dart 또는 실제 factory, 새 open_widgets.dart; 관련 위젯/coordinator 시험.
**Interfaces:** Task1 gateway + Task2 repository를 기존 BundleCoordinator의 공통 busy/generation/미저장 응답 경계에 연결한다. 선택한 대상 전송 확인·후보 접힘/수량 확인·이름 확인은 기존 검토/일괄 추가 동작에 포함한다.

- [x] 자유 후보 검토→일괄 등록, 수동 이름 확인/대상선택→복귀 대조/수정복원/직접 체크 독립, 취소/늦은 응답/실패 입력 유지 시험을 먼저 실패시킨다.
- [x] 기존 사진·테마·상단 바로가기·체크 필터·수동 버튼을 유지하며 최소 연결만 구현한다.
- [x] 기존 단일/묶음/새 분석의 잠금과 저장만 재시도·세션 폐기 경계를 검증한다.

### Task 5: 전체 검증·Android·문서

- [x] 변경 파일 포맷·정적 분석·전체 모의 시험, 별도DB Android 통합(--no-uninstall), debug APK 빌드/가능한 보존 업데이트·hot reload 또는 restart를 확인한다.
- [x] 새 분석/기록/공통 잠금에 대한 독립 리뷰 후 필요한 회귀를 추가한다.
- [x] 시작 사본과 비교해 무관한 변경이 없음을 확인한다. 실제 기기 자료는 승인된 PC 로컬 보존 범위에서만 다룬다.
- [x] PROJECT_CONTEXT/AGENTS/README/설계 상태 및 실제 명령·결과·미검증 보고를 갱신한다. 품질 시험 보류/실제AI0회를 명시한다.
