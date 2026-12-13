# UI Simplification Implementation Plan

> **For agentic workers:** Use superpowers:executing-plans. User approved inline implementation; existing workspace/changes remain in place.

**Goal:** 승인된5가지 표현 간소화를 기존 기능/데이터를 보존하며 적용한다.
**Architecture:** Flutter 표현 위젯과 기존 콜백만 변경한다. 저장/인증/분석 계층이나 새 상태 관리/패키지를 추가하지 않는다.
**Tech Stack:** Flutter3.47.5/Dart3.13.4, Material3, 기존 기본 상태 관리/Navigator.
**Spec:** ../specs/2026-11-08-ui-simplification-design.md

## Global Constraints
- 블루·화이트·48dp·큰 글자/키보드·필수 수량/이름·전송 확인·실패 입력 유지.
- UI 간소화가 체크/수량 동의·저장/분석/사진 확정·UID/세대 권한을 바꾸지 않음.
- SQLite v10/31테이블·독립 사진/기록·원본/분석1024/미리보기2048 유지.
- 이전 미커밋 디코딩 수정 보존, 추가 AI/사진 품질 시험0회, 자동 커밋/푸시 없음.

## Review Focus
- 접힘 안의 필수 입력이 저장에서 검증되며 오류는 기본 화면에서도 알아볼 수 있음.
- 구형6종/이전 판정과 현재 유효 판정을 접힌 요약에서도 구분함.
- 기록의 항목별 원래/수정/직접 체크·사진 제외/읽기 오류를 재배치 후에도 조회함.
- 작은 화면/큰 글자/키보드에서도 추가/확인/취소와 펼침에 접근함.
- 단순 사진 선택·펼침이 저장/분석 요청이나 체크 변경을 하지 않음.

## Tasks
1. [x] 점검/사진의 축약 기본 화면·이름 확인/이전 판정 상세·사진 선택·접근성 실패 시험을 작성하고 RED를 확인한다.
2. [x] checklist_widgets.dart, trip_workspace.dart, open_widgets.dart, bundle_widgets.dart의 표현과 버튼 위계를 수정하고 관련 GREEN을 확인한다.
3. [x] 후보 선택/수량 확인·기록 목록 우선/상세 펼침·저장 경고/취소 보존 시험의 RED를 확인한다.
4. [x] open_widgets.dart, record_pages.dart, record_evidence_widgets.dart, save_record_dialog.dart를 수정하고 관련 GREEN을 확인한다.
5. [x] 전체 호스트 시험·변경 파일 포맷·정적 분석·일반 APK 빌드·합성 렌더/독립 검토를 수행한다.
6. [x] 제거 없는 Android 업데이트 전후 자료 비교·실행/AI0 확인, 최신 요구사항/검증 보고·남은 한계를 갱신한다.

최종 결과: docs/UI_SIMPLIFICATION_STATUS.md. 전체513개/조건부1개·합성 렌더1개 통과, 분석/빌드 정상. 실제 v10/31테이블과 사진5개 동일·AI 생성0. 실물/TalkBack·Android 자동 통합 시험은 이번 범위에서 재실행하지 않았다.

기존 미커밋 작업과 합쳐 커밋하지 않는다. 각 단계는 관련 시험으로 검증하며 전체 시험은 통합 완료 단계에서 수행한다.
