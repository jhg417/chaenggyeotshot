# 사진 후보 상세·복귀 체크 확인 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Track tasks below.

**Goal:** 후보를 간결하게 펼쳐 편집하고 복귀 사진 분석 후 직접 체크를 일괄 저장한다.

**Architecture:** 기존 화면/컨트롤러/SQLite 경계를 유지한다. 선택적 저장 인터페이스로 기존 테스트 저장소와 호환하고 복귀 체크의 짧은 트랜잭션만 추가한다.

**Tech Stack:** 기존 Flutter/Dart·Material3·SQLite v7·Firebase AI Logic.

**Spec:** ../specs/2026-10-31-checklist-review-design.md

## Global Constraints

- 기존 미커밋 변경과 모든 데이터 보존. 커밋/초기화/제거 없음.
- 실제 사용자 DB를 테스트에 사용하지 않음. Android 통합은 별도 DB와 --no-uninstall.
- 체크는 사용자 직접 선택, AI 판정과 독립. 전체 저장 성공 후 UI 반영.
- 현재 테마와 320px/큰 글자/키보드 접근성 유지. Flutter 검증은 직렬 실행.

## Review Focus

숨은 입력 검증, 중복 후보, 오래된 사진/화면/UID, 부분 저장 실패, 분석 완료 후 다른 단계의 창 표시.

## Tasks

- [x] 1. 후보 상세 접기/펼치기 및 입력 보존·검증 위젯 시험.
- [x] 2. 복귀 체크 검토 모델/원자적 저장/컨트롤러와 오류·경계 시험.
- [x] 3. 복귀 확인 창/성공 콜백·출발 대조 접기·화면 시험.
- [x] 4. 통합·회귀·정적 분석·Android 빌드/실행 및 자료 보존 확인, 문서 갱신.
