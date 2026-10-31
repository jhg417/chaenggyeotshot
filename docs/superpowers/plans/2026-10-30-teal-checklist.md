# 청록색 점검 화면 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 승인 시안의 공통 테마와 점검 UI를 기존 데이터·독립 체크·기록 동작을 보존하며 적용한다.
**Architecture:** app_theme.dart의 공통 ThemeData를 정상·초기화 화면에 공유한다. checklist_widgets.dart는 표현과 콜백만 담당하고 trip_workspace.dart는 기존 컨트롤러를 그대로 연결한다.
**Tech Stack:** Flutter 3.47.5 / Dart 3.13.4, 기본 Material 3·Navigator·ChangeNotifier, 기존 SQLite v4.
**Spec:** ../specs/2026-10-30-teal-checklist-design.md

## Global Constraints

- 새 패키지·DB 마이그레이션·인증/저장소/컨트롤러 변경 없음.
- 저장 성공 전에 체크·집계 변경 금지. 출발/복귀 및 사진 판정/직접 체크 독립.
- Android 통합 시험은 별도 DB와 --no-uninstall. 실제 사용자 DB는 보존 후 비교.
- 사용자가 지정한 APP_PROJECT26 기능 브랜치에서 직접 실행. 기존 .agents/는 보존.

## Review Focus

- 이름 영역 탭·체크박스 탭이 각각 한 번만 저장하며 편집 메뉴는 체크하지 않는다.
- 저장 대기·실패에서 체크를 선반영하거나 자동 저장 성공으로 안내하지 않는다.
- 320dp·글자2배·긴 이름/메모에서도 목록과 기록/추가/대상 관리 접근 가능.
- 필터는 집계·기록 복사 대상을 바꾸지 않고 대상 제외·재포함은 체크 보존.
- 공통 테마가 인증·등록·기록 창에 새 겹침을 만들지 않는다.

### Task 1: 화면 회귀 기준
Files: test/checklist_design_test.dart, 기존 UI 시험.
- [x] 이름 영역 탭, 메뉴 분리, 저장 대기/실패, 단계 독립 시험을 추가하고 기존 화면에서 실패 확인.
- [x] 작은 폭·큰 글자·긴 내용의 단계 전환/스크롤/기록 접근 시험을 추가.

### Task 2: 테마와 점검 화면 적용
Files: lib/theme/app_theme.dart, lib/app.dart, lib/bootstrap.dart, lib/features/trips/checklist_widgets.dart, lib/features/trips/trip_workspace.dart.
Interfaces: ThemeData buildAppTheme(); 체크 UI는 기존 PackingItem/ChecklistStage와 콜백을 받는다.
- [x] 공통 색상·글자·48dp 조작·모서리를 정의하고 두 MaterialApp에 연결.
- [x] 단계 선택·현황·준비물 행·하단 행동을 연결. 단일 스크롤과 줄바꿈으로 공간 확보.
- [x] 문구가 바뀐 기존 시험은 안정된 add-item 키로 접근하도록 수정. 기존 비즈니스 단언은 유지.
- [x] 포맷·관련 시험·전체 시험·정적 분석 확인.

### Task 3: Android와 최종 검토
Files: integration_test/return_checklist_test.dart, docs/TEAL_CHECKLIST_STATUS.md, PROJECT_CONTEXT.md, README.md, AGENTS.md.
- [x] 별도 시험 DB에서 출발·복귀·기록 통합 시험과 화면 캡처.
- [x] 실제 자료 보존 후 일반 debug 앱 데이터 유지 업데이트/실행, hot reload 또는 restart.
- [x] 소유권·전체 원본 열·기록 보존 비교 및 독립 검토. 실제 결과·제한만 문서화.

## 진행 기록

- 기준 시험: 기존 74개 통과. SDK 잠금 파일 접근 때문에 승인된 확장 실행을 사용했다.
- Ruling: 사용자가 지정한 복사 프로젝트의 기존 기능 브랜치에서 직접 구현한다. 새 checkout으로 로컬 Firebase 설정·기기 검증 연결을 바꾸지 않는다.
- Task 1~3 complete: 최종 전체78개·Android4개 통과, 정적 분석 문제 없음, 일반 앱 debug 빌드/업데이트·hot reload 성공. 실제 네 테이블 전후 해시 동일. 상세 증거는 ../../TEAL_CHECKLIST_STATUS.md.
- 독립 검토 P0~P2 없음. 두 P3 시험 보완을 모두 반영해 탭당 저장 횟수·확대 화면 추가/대상 관리 조작까지 통과.
- Ruling: 사용자 검토를 위해 현재 checkout에 변경을 남기며 자동 커밋·병합·push하지 않는다.
