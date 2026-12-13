# UI/UX 작업 동선 간소화 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 사용자 승인 5가지 개선을 기존 UI와 저장 경계를 유지하며 적용한다.
**Architecture:** 표현 위젯과 UI 동선만 변경한다. 기존 사진 confirm과 자유 분석·검토 함수를 공유하고 모든 권한/세대/영수증은 기존 coordinator에 둔다.
**Tech Stack:** Flutter/Dart, Material3, 기본 Navigator, 기존 SQLite/Firebase와 패키지.
**Spec:** docs/superpowers/specs/2026-11-11-ux-flow-refinement-design.md

## Global Constraints

- SQLite v10/31테이블·모든 기존 자료·원본·두 체크·사진·불변 기록 보존.
- 실제 AI 호출·사진 품질 시험·초기화·제거·모델/프롬프트/설정 변경 없음.
- 사용자 승인된 현재 미커밋 코드 위에서 작업하며 별도 커밋/푸시하지 않음.

## Review Focus

- 편집 실패/취소 뒤 분석 동의/SDK 호출이 생기지 않을 것.
- 이름 저장 중/UID·단계 변경/늦은 조회 뒤 전송 권한을 재사용하지 않을 것.
- 대표 사진 선택이 순서/원본/판정/체크를 변경하지 않을 것.
- 수량의 음수/빈 값·변경 후 확인 해제·저장 실패 입력 보존.
- 320px·큰 글자·키보드에서 저장/취소·추가 촬영과 오류 안내 접근.

### Task 1: 목록·대기·후보를 압축

**Files:** checklist_widgets.dart, trip_workspace.dart, open_widgets.dart, analysis_activity_widgets.dart와 관련 widget 시험.
**Interfaces:** 기존 체크/필터/후보 입력 callbacks 유지; 새 공개 저장 API 없음.
- [x] 현재 기대를 새 상태·빈 목록·접힘 밖 수량 입력·단일 진행 문구 시험으로 갱신하고 RED 확인.
- [x] 반복 이름 버튼/평시 자동저장/0개 제어/단계 칩을 정리하고 수량 입력을 접힘 밖으로 이동.
- [x] 관련 시험 GREEN 및 실패·큰 글자 회귀 확인.

### Task 2: 사진 편집→명시적 분석과 복귀 전송 통합

**Files:** bundle_widgets.dart, open_widgets.dart, trip_workspace.dart, ux_photo_navigation_test.dart, open_workspace_test.dart, bundle_photo_preview_test.dart.
**Interfaces:** showBundleEditor는 분석 진행 선택 여부를 반환하고, 공통 runOpenAnalysis는 현재 context/여행/단계 guard와 기존 callbacks를 소비한다. 기본 편집 호출은 저장만 호환.
- [x] 직접 진입/취소/저장만/확정 후 전송·전송취소/동일 창 복귀 동의 시험 RED 확인.
- [x] 대표 편집 사진·번호 선택·고정 추가/저장, 공통 UI 분석 흐름, 사진 바로가기·전송 확인 통합 구현.
- [x] 모의 응답 전체 동선·체크 독립·수정/복원·세대/실패 시험 GREEN 확인.

### Task 3: 회귀·시각·문서

**Files:** PROJECT_CONTEXT.md, AGENTS.md, docs/UX_FLOW_REFINEMENT_STATUS.md와 필요한 관련 시험.
**Interfaces:** 이전 이력은 보존하며 새로운 AC와 실제 시험 결과만 추가.
- [x] 변경 파일 포맷, 전체 호스트 시험, 분석, debug APK 빌드·합성 렌더 확인.
- [x] 읽기 전용 독립 리뷰와 필요한 수정/회귀를 완료.
- [x] 현재 상태·보존 경계·실제 명령/결과·미검증 기록. 커밋/푸시 없음.
