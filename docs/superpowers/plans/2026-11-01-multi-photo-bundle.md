# Multi-photo bundle implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Follow the tasks in order and keep the ledger in work/multi-photo-implementation/progress.md.

**Goal:** Implement the approved multi-photo design v0.1 without losing existing state.
**Architecture:** Add optional bundle models/repository alongside the legacy single-photo path. Keep file work outside DB transactions, reuse the current authentication epoch, file gates and Navigator, and dispatch records by attachment family.
**Tech Stack:** Existing Flutter/Dart, sqflite, image_picker, Firebase AI Logic. No additional package.
**Spec:** docs/superpowers/specs/2026-10-31-multi-photo-bundle-design.md (user approved 2026-11-01).

변경사항:
- 단계별 최대 3장을 편집·확정하고 한 번에 분석한다.
- 같은 종류는 후보 하나로 검토하고 수량은 직접 확인한다.
- 사진별 근거와 기록별 독립 사진 복사본을 보관한다.
- SQLite v9는 기존 자료를 바꾸지 않고 9개 테이블만 추가한다.

제안:
- 추가 제품 정책 제안은 없다. 승인한 MP-01~12를 구현한다.
- 실제 외부 AI 속도·정확도 시험은 별도 사용 승인 범위를 확인한다.

## Global constraints

- Maximum 3 photos/stage; one SDK generation/user request; 40s model response timeout; no automatic generation retries.
- Metadata-free PNG sequential preparation; 4MiB/image, 12MiB total, serialized input <=18,000,000 bytes; response <=32KiB, reason <=120 runes, schemaVersion 2, initial output cap6144, same Flash-Lite/MINIMAL.
- Exact slots x kinds; seen > uncertain > all not_seen aggregate any_seen_v1. Failure/missing never becomes not_seen.
- Manual positive quantity with explicit confirmation; one candidate/kind; existing/sibling same-kind/name excluded unless separate-add consent; never merge or sum.
- UID/epoch, trip/stage/set membership/order/purpose/kind/revision snapshots and receipt-first retries; no old set republishing or deleted-item resurrection.
- Preserve all 14 existing tables during migration; create exactly9 empty tables. Legacy only when no current set; explicit empty set suppresses legacy fallback.
- Records have exactly one v8/v9 attachment family; per-item actual analysis source and <=3 raw findings, not a global18 evidence cap. Independent copy/photo/record, explicit failed-photo exclusion only.
- Preserve existing blue-white UI, independent checks, CRUD, return targets/only items, filtering, autosave and all records. Never remove app, reset DB, transmit user photos or invoke AI to diagnose without authorization.
- Android integration: separate test DB, --no-uninstall. Actual-device upgrade only after existing approved local preservation procedure.
- Work in user-designated existing project and feature branch; do not relocate the Android Studio project, rewrite history or auto-push. Preserve .agents/.

## Review focus

- Receipt returned after newer set/analysis or item deletion must not repaint/resurrect old current state (Task1/2).
- Mixed discovery origins and latest comparison within one set must survive a record with >18 evidence rows (Task3).
- Old/new picker journals and A->B->A before a frame must never import into a different session (Task2).
- Record cleanup must union both attachment families for all UID and active leases, skipping deletion on read failure (Task3).
- Small screen / 2x text / keyboard retains quantity confirmation and cancel/save access (Task2/3).

### Task 1: additive bundle persistence and validated models

**Files:** new lib/features/bundles/bundle_models.dart, bundle_repository.dart, bundle_store.dart; lib/features/trips/trip_repository.dart; test/bundle_models_test.dart, bundle_repository_test.dart, bundle_migration_test.dart. Archive table DDL may live in a separate bundle_record_store.dart owned here; archive behavior is Task3.
**Interfaces:** Produce an optional BundleRepository implemented by SqliteTripRepository, with immutable current-set/legacy snapshot, journal CRUD, atomic publish/receipt, analysis begin/publish/finish/overview/override and atomic discovery apply. Reuse StagePhoto, AnalysisKind/Finding/Verdict/Mapping and DiscoveryChoice/Receipt where safe. Models and methods must be documented in work/multi-photo-implementation/task-1-contract.md before handoff.
- [x] RED: real SQLite migration test preserving old rows/schema/indices/seq, empty/ordered set publication and UID denial; strict schema2 parser/aggregate failure tests.
- [x] GREEN: exactly9 additive tables, all current state store operations, legacy read/no-op/empty/receipt semantics, raw and aggregate storage, comparison priority and actual discovery sources.
- [x] Verify targeted tests, format and static analysis; adapt current-version-only expectations in old tests from8 to9 while retaining historical fixtures.
- [x] Review diff and report interfaces/results; no commit/push.

### Task 2: photo editing, joint analysis and checklist UI

**Files:** new bundle_coordinator.dart, bundle_widgets.dart and bundle gateway; existing photo gateway/coordinator protection, Firebase gateway, trip_workspace.dart, bootstrap/app wiring, related host/widget tests.
**Interfaces:** Consume Task1 contract. Reuse existing PhotoFileStore, PhotoCoordinator single external-request arbiter and authenticated session epoch. Reuse return review transaction for direct checks.
- [x] RED: multi-pick limit/cancel/recovery/dedup/draft failure, one request exactN×K and image/payload limits, snapshot/UID late response, quantity-confirmation duplicate candidates and UI access tests.
- [x] GREEN: 0..3 editor/zoom/reorder, persistent pending manifest, explicit bundle publication, one SDK call and strict response, editable/restorable per-item aggregate, candidate apply and return review on success.
- [x] Verify all related tests and unchanged blue-white UI regression; no real AI requests and no commits/push.

### Task 3: record attachment family dispatch and final verification

**Files:** record evidence model/repository/store/coordinator/files/widgets and save dialog/pages, bundle_record_store.dart, trip facade, tests and integration_test/multi_photo_bundle_test.dart; PROJECT_CONTEXT.md, AGENTS.md, README.md, docs/MULTI_PHOTO_STATUS.md.
**Interfaces:** Reuse immutable bundle snapshots from Task1/2 and existing base inspection snapshot save helper. Preserve old record format0/1 readers.
- [x] RED: legacy vs v9 family dispatch, mixed origins >18 findings, 3 independent copies/failed-slot explicit exclusion, receipt before current context, allUID deletion/cleanup safety and read-only details.
- [x] GREEN: atomic record body/attachment persistence, independent file lifecycle, correct ordered display and local attachment errors.
- [x] Run complete host suite serially, analyze, debug APK, dedicated Android --no-uninstall integration and hot reload/restart after wiring. Follow preservation checks before any actual app upgrade. Document exact performed vs unverified checks.
- [x] Fresh-context final review then correct important issues with regression tests. Update requirements/working instructions and short Korean change/proposal summaries (each <=5 lines).
