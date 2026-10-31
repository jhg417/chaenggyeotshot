# 사진·AI 점검 기록 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development. Track tasks below.

**Goal:** 승인 v0.1대로 기록별 독립 사진과 원래/수정 판정을 불변 기록으로 저장·조회·삭제한다.

**Architecture:** 기존 체크 스키마/화면 경계를 유지한다. SQLite v8 새2테이블과 사진 파일 준비→DB 커밋→안전 정리를 분리한다. 기존 기본 Navigator/상태 관리와 UID 세션을 재사용한다.

**Tech Stack:** 현재 Flutter/Dart·sqflite·path/path_provider·기존 사진 파일 검증. 새 패키지/모델 없음.

**Spec:** ../specs/2026-10-31-record-photo-ai-design.md (2026-10-31 사용자 RE-01~08/독립 복사/v8 구현 승인)

## Global Constraints

- 기존 미커밋 전체 변경·현재 DB/사진/기록/체크/UID/ID 보존. 커밋·제거·초기화 없음.
- 현재 사진1장/단계 기준. 사용자는 여러 장·중복 처리는 다음 설계로 선택했다.
- 기존12테이블 전체 열/값/DDL·인덱스·시퀀스 유지. v8 새2테이블과 기존 기록의 legacy 머리말만 추가.
- 원래 AI/수정/직접 체크 분리, 현재 단계/사진/종류/revision/출처 검증, 데이터 기반 모델 metadata 복사.
- Android는 별도 시험 DB/합성 사진/모의 AI, --no-uninstall. 실제 기기는 기존 허용된 로컬 보존본부터 확보.
- Flutter test/analyze/build 명령 직렬 실행. 같은 파일 소유 분리. 소스 해시/보존본 work/record-evidence/before/.

## Review Focus

기존 legacy 기록 누락/가짜 소급, comparison/discovery ID 충돌, 사진 복사/DB 실패·원자성, 계정/사진/단계/항목 변경과 늦은 응답, 전체 UID 파일 보호/정리 실패.

## Tasks

- [x] 1. 저장 모델·v8 마이그레이션·snapshot 준비/확정/조회/삭제·UID와 원자성 저장 시험.
  - 기록 모델/store와 trip_repository 계약. 기존 체크 SQL 공통 재사용, legacy 호환. 준비 snapshot과 재조회 검증, 동일 key 영수증.
  - 의미 있는 RED→GREEN: 기존12테이블/기록 보존, 실패 DDL 롤백, frozen 원래/수정/출처 metadata, 대상/단계/UID, 같은 key/손상.
- [x] 2. 기록 전용 파일·저장 coordinator/RecordSaveAttempt·공유 원본 보호·안전 정리 시험.
  - 새 파일/store/coordinator, photo_file_store의 공유 읽기/정리 gate. 현재 바이트 복사/검증/원자 게시, 활성 토큰/모든 UID 보호.
  - RED→GREEN: 실패/누락/제외/재시도, commit 뒤 응답 유실, 취소/계정 전환, 원본 정리 경합, 기록 삭제와 파일 정리 실패.
- [x] 3. 기존 기록 저장/목록/상세/삭제 화면 연결·읽기 전용 사진/판정·관련 UI 시험.
  - 기존 테마/체크/판정 편집 UI 유지. 작은 화면/큰 글자/키보드, 저장 실패 재시도/사진 제외, legacy/누락 첨부 지역 오류.
- [x] 4. 새 Android 통합·기존 회귀·정적 분석·일반 APK/hot restart·실제 자료 v7→v8 보존과 문서 갱신.
  - 신규/기존 통합 separate DB/no-uninstall. 실제 앱 제거 없음. 다중 사진은 다음 설계 제안/미구현으로 명시.
