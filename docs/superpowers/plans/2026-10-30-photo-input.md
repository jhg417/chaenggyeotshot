# Photo Input Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans and test-driven-development. Independent storage/file work may use dispatching-parallel-agents. Track tasks below.

**Goal:** Implement the approved photo-input design, retaining existing UI, four SQLite tables, account separation and both checklist states.

**Architecture:** A PhotoRepository shares the current SQLite connection; v5 adds two tables only. PhotoFileStore owns bounded import/validation/publication/cleanup. One app-level PhotoCoordinator serializes external input, confirmation and recovery. Optional injection keeps existing tests independent of native plugins.

**Tech Stack:** Existing Flutter/Dart/sqflite/path; image_picker ^1.2.4 and path_provider ^2.1.6.

**Spec:** docs/superpowers/specs/2026-10-30-photo-input-design.md (user approved implementation 2026-10-30).

## Global Constraints
- Keep the current uncommitted teal UI in APP_PROJECT26; no reset, stash, commit, branch change or worktree copy that loses it.
- One current photo per UID/trip/stage; explicit confirmation, cancellation preserves previous photo.
- JPEG/PNG/static WebP only, 0 < bytes <=20MiB, <=50MP; decode longest side <=2048.
- No AI calls or changes to direct checks/history. History remains a manual snapshot without photos.
- Keep original gallery/camera file untouched. Store only validated app-owned token filenames.
- Recovery requires valid pending UID/trip/stage/expected photo and age <=24h. Never auto-confirm.
- Add-only v5, old four tables unchanged. No nested upgrade transaction. Integration tests use separate DB and --no-uninstall.

## Review Focus
- Late selection after cancellation/account switch cannot commit or delete a current photo (coordinator tests).
- DB failure after publication preserves previous photo and allows retry (repository/coordinator tests).
- File growth, corrupt/animated inputs and missing stored files leave checklist usable (file/UI tests).
- Process recovery without matching pending context is discarded (coordinator tests).
- Migration from v1-v4 and deletion of a trip preserve all other records/accounts (SQLite tests).

## Interfaces
Models in features/photos/photo_models.dart: PhotoSource.camera/gallery; PhotoImageInfo(mimeType,byteLength,width,height); PendingPhotoRequest(token,ownerId,tripId,stage,source,expectedPhotoId,startedAtUtcMs); StagePhoto(id,ownerId,tripId,stage,source,addedAtUtcMs,utcOffsetMinutes,info); PhotoFailure(message).

PhotoRepository in photo_repository.dart: getPhoto(ownerId,tripId,stage), getPendingPhotoRequest(), beginPhotoRequest(request), cancelPhotoRequest(ownerId,token), commitPhoto(request,photo)->StagePhoto, protectedPhotoIds()->Set<String>. SqliteTripRepository implements this additional interface; TripRepository stays unchanged.

PhotoFileStore(Directory root): importPhoto(XFile input,String token)->PhotoImageInfo, publish(token), stagingFile(token), objectFile(id), discard(token), cleanup(Set<String> protectedIds), validateStored(StagePhoto). It uses photos/staging/<token>.part|ready and photos/objects/<id>.img under root. newPhotoToken() uses Random.secure.

PhotoGateway: pick(PhotoSource)->Future<XFile?>; recover()->Future<XFile?>. ImagePickerPhotoGateway implements it.

### Task 1: SQLite metadata and preservation
- [x] Write/run RED tests for additive v5 migration, owner/CAS checks, pending lifecycle, record and opposite-stage preservation.
- [x] Implement models/repository and shared connection photo store; preserve old TripRepository API.
- [x] Run targeted SQLite tests GREEN.

### Task 2: Files and native gateway
- [x] Write/run RED file tests for bounded validated copy, original preservation, static formats, token/path safety and protected cleanup.
- [x] Implement bounded file validation/publication and image_picker gateway.
- [x] Add packages; run file tests GREEN.

### Task 3: Coordinator, recovery and current UI integration
- [x] Write/run RED tests for cancel/late response, failed confirmation, account replacement, recovery and restart.
- [x] Implement coordinator; initialize optionally in bootstrap and pass under account-keyed Navigator.
- [x] Add compact themed photo card and scrollable zoomable preview; keep checklist layout/actions and guard final mutation only.
- [x] Run targeted controller/widget tests GREEN and existing suite.

### Task 4: Android and completion
- [x] Exclude only app_flutter/photos from old/new Android backup rules.
- [x] Preserve actual app DB/files before native tests; run separate photo DB integration, APK update, restart/hot reload, runtime checks.
- [x] Review whole change, fix meaningful findings; update context/agent/readme/status documents with actual results and limits.
- [x] Leave unrelated/user UI changes intact; no commit/push.

## Progress
- Baseline: existing 78 tests passed (2026-10-30). Flutter SDK lockfile requires expanded execution; SDK unchanged.
- Ruling: user explicitly requested implementation in existing APP_PROJECT26 preserving current uncommitted UI; work in place on feat/auth-sqlite-trips.
- Ruling: implementation request approves PH-01..06 design and proposed dependencies/v5, not AI/model selection.

- Completed: unit/widget112; Android photo1 + return2 + history2 + actual native camera/gallery1; analyze clean; APK update/hot restart and original four-table SHA-256 unchanged at SQLite v5. No commit/push.
