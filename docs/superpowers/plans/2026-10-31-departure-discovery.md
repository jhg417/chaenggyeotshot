# 출발 사진 자동 목록 생성·복귀 대조 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 준비물0개에서도 출발 사진으로 후보6종을 검토/일괄 추가하고, 그 목록을 복귀에서 바로 대조한다.

**Architecture:** 기존 UID별 AnalysisCoordinator의 busy/세대·취소 경계를 공유한다. 발견 저장은 새 store/모델로 분리하고, 기존 단계 판정에 준비물별 유효 발견 출처를 fallback으로 합친다. SQLite v7은 새2테이블만 추가하고 기존 행은 재작성하지 않는다.

**Tech Stack:** 기존 Flutter/Dart·Material3·ChangeNotifier/Navigator·sqflite·Firebase AI Logic. gemini-3.5-flash-lite/MINIMAL, 새 패키지 없음.

**Spec:** [승인 v0.3](../specs/2026-10-31-departure-discovery-design.md). 2026-10-31 사용자 구현 요청으로 DG-01~08 권장안·v7을 승인했다. 문서의 종전 ‘미승인/미구현’ 표기는 구현 전 상태이며 완료 보고까지 구현 완료로 바꾸지 않는다.

## Global Constraints

- 현재 후보6종만, 사진1장·PNG4MiB·40초·자동 생성 재호출0회. 추가 실제 Gemini 호출 없이 모의 SDK/별도 DB로 검증한다.
- 검토 후 선택 항목만 원자적으로 추가. 수량 기본1, seen 기본선택·uncertain 미선택·not_seen 제외. 동종/공백 제거 동명 기본 제외, 명시적 별도 추가만 허용.
- 기존 ID/UID/속성·체크/대상/전용·원래 판정/수정·사진·불변 기록 보존. 새 항목 두 체크false/복귀 대상true/전용false·종류 함께 저장.
- 사진 확정 자체로 생성/외부 요청/체크 변경 없음. 생성과 기존 대조·수동 등록 구별, 복귀 생성 없음.
- 로그/시험 fixture에 실제 사용자 사진/UID/토큰/응답 원문을 넣지 않는다. App Check/Auth·기본 AI 활성화 정책 유지.
- Android 통합은 별도 DB·`--no-uninstall`. 기존 사용자 기기는 로컬 보존본/해시 대조 후 자료 유지 업데이트, 앱 제거/DB 초기화 금지.
- 기존 미커밋 상태를 보존한다. 이 작업은 기존 feat/auth-sqlite-trips 경로에서 진행하며 자동 커밋/푸시·worktree 전환을 하지 않는다. 전후 소스 보존본은 Git 제외 work/departure-discovery.

## Review Focus

- 기존 analysisId와 발견 batchId 충돌, 오래된 판정 수정창·같은 사진 새 대조 성공/실패 후 fallback/override.
- 커밋 성공 뒤 응답 유실·적용 후 항목 삭제·같은 배치 다른 입력에서 중복 추가/복원 차단.
- 관련 동종/동명 변화만 충돌 재검토, 체크/수량/메모 변경 보존·수동 등록 동시성.
- 빈 목록/불확실/0후보·취소/사진 교체/여행 삭제·A→B→A·재실행 중단/저장 재시도.
- v1~v6→v7 전체 기존 값·DDL/인덱스/ID 순서 보존·DDL 실패 롤백, 기존 기록 독립 보존.

## 구현 결정

- 중복 입력 검증용 payload key는 정규화 JSON의 안정적 문자열 비교로 구현할 수 있다. 암호학적 해시가 필요한 보안 경계가 아니므로 새 패키지를 추가하지 않는다. 동일 입력 판별·원자성과 저장 영수증은 설계대로 유지한다.
- 기존 AnalysisRepository를 구현하는 시험 가짜를 깨지 않도록 별도 DepartureDiscoveryRepository 인터페이스를 추가한다. SqliteTripRepository가 둘 다 구현하고 coordinator가 발견 지원 여부를 확인한다.
- 기존 AnalysisItemResult에 출처 종류(comparison/discovery)를 기본comparison으로 추가해 이전 생성자/시험을 보존한다. 숫자 ID만으로 수정/복원을 라우팅하지 않는다.
- 모델/API/프롬프트의 존재 응답 계약은 유지한다. 후보6종 전체를 보내는 로컬 발견 목적을 추가하며 새 단계별 AI 모델은 만들지 않는다.

## Task 1 — 모델·SQLite v7·출처/추가 저장

담당 파일: 새 lib/features/analysis/discovery_models.dart, discovery_repository.dart, discovery_store.dart; 기존 analysis_models.dart, analysis_store.dart, lib/features/trips/trip_repository.dart. 관련 repository/model 시험과 현재 버전 기대값만 조정한다.

- [x] 마이그레이션/원자성/기존 판정 보존 시험을 먼저 실행해 실패 확인.
- [x] 빈 목록 가능한 DiscoveryRequest/Batch/Review/Choice/Receipt 및 원래 결과/충돌 snapshot 계약 정의. 다른 담당자용 계약을 work/departure-discovery/contracts.md에 기록.
- [x] v7 새 batches/kinds2테이블·제약/인덱스·업그레이드 추가, 기존 테이블/값 변경 없음.
- [x] 시작/성공 결과 저장/중단/검토 읽기·충돌 재조회/일괄 추가/영수증 재시도 구현.
- [x] 기존 단계 결과 우선+출발 발견 fallback·출처별 수정/복원·오래된 출처 차단 구현.
- [x] repository 시험 통과·기존 버전 관련 회귀 조정·정적 검토.

## Task 2 — 공유 coordinator·취소/재시도

담당 파일: analysis_coordinator.dart 및 필요하면 별도 discovery coordinator part, 새 test/departure_discovery_coordinator_test.dart. Task1 계약에 의존하며 저장소/모델 파일은 수정하지 않는다.

- [x] 같은 busy/세대에서 빈 목록 발견·종류6개·정상0후보·늦은 응답/저장 실패·취소/계정 변경 시험 실패 확인.
- [x] 발견 시작/후보 재조회/검토/일괄 적용·로컬 저장만 재시도 추가.
- [x] refreshTrip·사진 교체·dispose/cancelForTrip와 기존 대조 동시성 연결. 기존 대조/판정 수정 동작 보존.
- [x] 이전 후보 실패 보존·이전 세대 입력 차단·검토 세션 소유권/취소·커밋 후 ack 유실 처리 확인.
- [x] coordinator 기존/새 시험 통과.

## Task 3 — 기존 UI에 발견·검토 연결

담당 파일: analysis_widgets.dart, 새 discovery_widgets.dart, trip_workspace.dart의 최소 연결, 새 test/departure_discovery_ui_test.dart. Task1/2 계약을 읽고 모델/저장소/coordinator 파일은 수정하지 않는다.

- [x] 빈 출발 목록의 발견 행동/후보 기본 선택·충돌 기본 제외·기본수량1·편집/실패 입력/중복탭·큰 글자/키보드 시험 실패 확인.
- [x] 사진 입력과 생성 버튼 연결, 외부 전송 안내 유지. 출발 발견 주 행동·기존 대조 보조 행동·복귀 대조만 제공.
- [x] 후보 검토·별도 추가 의사·선택N개 일괄 저장·취소/0선택·이전 결과/추가대기·새 항목 생성 후 목록/요약 새로고침.
- [x] 출처별 기존 판정 UI/직접 체크 유지, 기존 테마/공통 준비물 행 보존.
- [x] UI/기존 회귀 시험 통과.

## Task 4 — 통합·독립 검토·Android·문서

- [x] Task1~3 변경을 검토하고 필요한 오류 경계 보완. 코드 검토 결과/수정 시험을 ledger에 기록.
- [x] 별도 시험 DB로 네이티브 v7+발견→추가→출발 체크→복귀 대조/재연결/기록 보존 Android 시험 추가, `--no-uninstall` 실행.
- [x] 변경 Dart 포맷·정적 분석·전체 단위/화면 회귀·debug APK 빌드·hot restart 확인.
- [x] 실제 기존 기기의 DB/앱 사진 로컬 보존 및 v6→v7 전후 비교, 자료 유지 업데이트·기존 로그인/여행 화면 확인.
- [x] PROJECT_CONTEXT/AGENTS/README/설계/완료 보고를 실제 승인·구현·검증 범위로 갱신. AI 실제 호출0회와 품질 한계 구분.
- [x] 최종 독립 검토 지적을 해결하고 최종 결과/미검증·UI 채팅 인계 보고.


## 완료 검증

2026-10-31 Task1~4 완료. 사용자 실제 DB/사진 보존·검증 내용과 처음 발견한 결함/보완은 [구현 보고](../../DEPARTURE_DISCOVERY_STATUS.md)를 따른다. 최종211개 host/1skip·Android8개·분석·일반 빌드/업데이트/hot restart 확인, 추가 실제 AI0회·커밋/푸시 없음.
