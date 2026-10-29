# Firebase 로그인·SQLite 여행 등록 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 승인된 이메일 인증과 계정별 여행·물품 생성·조회·SQLite 보존을 제공한다.
**Architecture:** Firebase 인증 경계와 SQLite 저장소를 분리한다. 인증 UID별로 전체 작업 화면을 교체하고 각 저장소 요청에 UID를 전달한다. Flutter 기본 상태 관리와 화면 이동을 사용한다.
**Tech Stack:** Flutter/Dart, firebase_core, firebase_auth, sqflite, path. 개발 검증용 sqflite_common_ffi.
**Spec:** `outputs/SQLITE_EMAIL_AUTH_DESIGN.md` — 2026-10-29 사용자 승인. SQLite·Firebase Authentication 및 현재 폴더 복사 선택을 반영한다.

## Global Constraints
- Android 앱, Flutter/Dart 유지. 기존 원본 프로젝트 보존.
- 비밀번호를 SQLite에 저장하지 않는다. 동기화·AI·삭제/수정 기능은 이번 범위 밖.
- 이름 필수, 수량 기본 1·양의 정수, 메모 선택. 동일 이름은 별도 ID로 유지.
- Firebase 프로젝트는 현재 없음. 실제 설정을 만들거나 사용자 설정 절차와 연동 상태를 정확히 기록한다. 개발용 Auth Emulator를 실제 서비스 인증과 구별한다.
- 현재 사용자 지정 복사본에서 feature 브랜치로 작업한다. 추가 worktree로 사용자 지정 경로를 바꾸지 않는다.

## Review Focus
- 계정 교체·로그아웃 중 이전 화면·대기 결과가 새 계정에 노출되는지.
- 다른 UID의 여행 ID로 물품 조회·등록을 시도할 때 차단되는지.
- 저장 실패·취소·중복 제출 시 입력 및 DB가 일관적인지.
- 빈 이름·잘못된 수량·동명 항목과 재실행 후 보존.
- Firebase 설정 누락·인증/네트워크 오류를 로그인 성공으로 처리하지 않는지.

### Task 1: 계정별 SQLite 저장
**Files:** `lib/features/trips/trip_models.dart`, `lib/features/trips/trip_repository.dart`, `lib/features/trips/trip_controller.dart`, `test/trip_repository_test.dart`, `test/trip_controller_test.dart`, `pubspec.yaml`.
**Interfaces:** `TripRepository.listTrips(ownerId)`, `createTrip(ownerId, name)`, `listItems(ownerId, tripId)`, `addItem(ownerId, tripId, name, quantity, memo)`; immutable Trip/PackingItem; `TripController` is bound to one UID.
- [x] Write and run failing tests: real SQLite persistence, owner isolation, orphan rejection, invalid quantities, duplicate names, stale/disposed controller results.
- [x] Implement version-1 SQLite tables with foreign keys and transactions; validate at repository boundary.
- [x] Run related tests; expected all pass. Record evidence.

### Task 2: 인증 경계와 등록 화면
**Files:** `lib/features/auth/auth_gateway.dart`, `firebase_auth_gateway.dart`, `auth_page.dart`, `lib/features/trips/trips_page.dart`, `trip_detail_page.dart`, `registration_forms.dart`, `lib/app.dart`, `lib/main.dart`, `test/widget_test.dart`, `test/support/fake_auth_gateway.dart`.
**Interfaces:** AuthGateway exposes `Stream<AuthUser?>`, `signIn`, `register`, `signOut`; auth-root replaces a keyed authenticated workspace; forms save through controller/repository and close only after success.
- [x] Write and run failing widget tests for login/register validation, trip/item flows, cancel/failure/double submit and logout/account switch isolation.
- [x] Implement Korean Material screens, loading/empty/error/retry states, keyboard-safe forms and nested session navigation.
- [x] Add Firebase adapter and explicit client configuration, missing-config handling, debug-only Auth Emulator option.
- [x] Run all tests and analyze; expected green suite and no issues.

### Task 3: 통합·문서·검토
**Files:** `config/`, `firebase.json`, `README.md`, `PROJECT_CONTEXT.md`, `AGENTS.md`, tests as needed.
- [x] Verify SQLite constraints with real SQLite and authentication with emulator if available; distinguish mocked, local-emulator and cloud results.
- [x] Attempt Android build/run and actual Firebase setup; finish unaffected work if external sign-in is required.
- [x] Update approved decisions, implementation scope and exact remaining Firebase setup steps.
- [x] Fresh whole-change review, fix important findings with regression tests, final analysis/test run.

Execution: implement inline in the approved project copy; one fresh final review. No remote push or publication is included.
