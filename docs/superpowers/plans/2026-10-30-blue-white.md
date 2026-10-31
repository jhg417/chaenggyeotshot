# 블루·화이트 UI Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans inline. 사용자 승인된 UI 요구사항을 같은 프로젝트의 기존 미커밋 작업 위에 최소 변경으로 적용한다.

**Goal:** 기존 체크·사진·기록 기능과 데이터를 유지하며 블루·화이트 화면을 적용한다.
**Architecture:** 기존 ThemeData·Checklist 위젯·PhotoSection 표현 및 trip_workspace의 배치만 수정한다. 저장/인증/컨트롤러에는 손대지 않는다.
**Tech Stack:** Flutter 3.47.5 / Dart 3.13.4 / Material 3, 기존 패키지.
**Spec:** docs/superpowers/specs/2026-10-30-blue-white-design.md 및 이번 사용자 요청.

## Global Constraints

기존 미커밋 작업은 work/blue-white/before-sources와 source-hashes.json에 기준을 보존한다. 사용자 지정 현재 프로젝트에서 작업하며 다른 작업의 변경을 섞어 커밋하지 않는다. Android 시험은 --no-uninstall과 별도 시험 DB/사진 폴더를 사용한다. 앱 데이터 초기화·제거·보존본 덮어쓰기를 하지 않는다.

## Tasks

- [x] 1. 관련 화면 기준 시험 및 블루·화이트/대비/입력 접근성 회귀 시험을 먼저 실행한다.
- [x] 2. app_theme.dart·checklist_widgets.dart·trip_workspace.dart·photo_widgets.dart의 표현/배치를 구현하고 관련 시험을 통과시킨다.
- [x] 3. 전체 단위/화면·정적 분석·Android 별도 자료 통합 및 일반 앱 실행/hot reload를 확인한다. 실제 DB와 사진 전후를 비교한다.
- [x] 4. 변경 전 파일과 비교·검토하고 PROJECT_CONTEXT/AGENTS/README 및 검증 보고를 갱신한다.

## Review Focus

긴 물품명·수량·메모, 2배 글자/키보드, 수정 메뉴의 체크 오동작, 단계 전환/필터/사진 분리, 저장 실패·대기의 이전 상태 보존. 기존 화면·사진·저장 시험을 재사용하고 새 입력 접근 시험을 추가한다.

## Progress

기존 기능 브랜치와 미커밋 변경을 확인했다. 연결 기기가 없어 기존 Pixel_9_Pro AVD를 초기화 없이 실행했다.

관련 기존 화면5개 통과·새 디자인2개는 변경 전 실패를 확인했다. 적용 후 키보드 시험을 더해 관련8개 통과, 전체115개 통과, 정적 분석 문제 없음. 가로640×320·2배 글자의 사진 수단 선택/취소도 추가 확인했다. 읽기 전용 독립 검토에서 P0~P2 지적 없음; 실제 TalkBack·외장 키보드는 미검증으로 남긴다. Android 실행/데이터 비교는 진행 중이다.

최종: 실제 Android 화면에서 발견한 필터 대비 문제는 실패하는 회귀 시험을 추가하고 WidgetStateColor로 수정했다. 전체116개·정적 분석·Android5개가 통과했다. 일반 앱 최종 빌드/업데이트/실행·hot reload·오류 없음·로그인 복원, 실제 v5 여섯 테이블 및 사진 파일의 전후 동일을 확인했다. 저장/인증/컨트롤러/설정/의존성의 시작 해시는 보존했다. 작업 완료 보고는 docs/BLUE_WHITE_STATUS.md 참조. 기존 미커밋 작업을 섞어 커밋하지 않았다.
