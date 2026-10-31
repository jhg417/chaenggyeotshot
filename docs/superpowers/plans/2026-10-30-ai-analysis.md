# Firebase AI Logic 분석 기능 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [x]`) syntax for tracking.

**Goal:** 확정 사진 분석·물품별 판정·수정/복원을 추가하고 기존 UI·데이터·직접 체크·사진·수동 기록을 보존한다.

**Architecture:** AnalysisGateway/Firebase 구현, UID별 AnalysisCoordinator, 기존 SQLite 연결을 공유하는 AnalysisRepository/store를 분리한다. 네트워크는 기존 mutating과 분리하며 결과 게시·수정은 저장 성공 후만 반영한다.

**Tech Stack:** 기존 Flutter/Dart·ChangeNotifier·Navigator·sqflite·사진 패키지, 공식 firebase_ai/firebase_app_check. 서버·Firestore·Cloud Storage·직접 Gemini 키 없음.

**Spec:** [승인 설계 v0.2](../specs/2026-10-30-ai-analysis-design.md). 2026-10-30 사용자가 설계대로 구현 승인.

## Global Constraints

- 기존 여섯 테이블·인덱스·ID/UID/속성·두 체크·대상/전용·사진·수동 기록 보존. v6는 세 테이블/인덱스 추가만 수행한다.
- 사진1장·종류1~6개, 표준 종류 연결은 명시적 선택·기존 항목 기본 수동. 여섯 종류는 시험 후보이며 최종 합격으로 표시하지 않는다.
- AI 원래/수정 판정·직접 체크 분리. 같은 사진 재분석 실패는 이전 성공/수정 유지, 새 사진은 미분석.
- 앱 대기40초, 앱 자동 생성 재호출0회. 받은 결과 저장 재시도는 SDK0회. 늦은 응답/다른 UID/종류 revision 변화는 미채택.
- 블루·화이트·48dp·큰 글자·단일 스크롤 유지. AI 버튼은 기존 체크 InkWell/semantics 밖에 둔다.
- 실제 API 호출·콘솔/결제 변경은 실행하지 않는다. SDK 연결 코드는 구현하고 별도 설정 안내를 제공한다. 시험 기본 모델은 gemini-3.8-flash, catalog는 trial-v1이며 최종 지원 결정을 대신하지 않는다.
- 사용자 지정 APP_PROJECT26·기존 feature 브랜치에서 작업한다. 기존 미커밋 변경을 보존하며 커밋/푸시는 이번 요청에 포함하지 않는다.
- Android 시험은 별도 DB/사진 폴더·--no-uninstall. 실행 전 실제 사용자 DB/사진 보존 경로 확인. 앱 제거·초기화 금지.

## Review Focus

- 계정 A→B→A·이탈·사진/종류 변경 도중 응답: 이전 결과/메모리 저장 재시도가 새 맥락으로 들어가지 않음(Task2/3).
- DB 성공 확인 유실·저장 실패: SDK 추가 호출 없이 같은 요청만 저장, 원래 값/체크 불변(Task1/2).
- 동명/같은 종류 복수 항목·종류 ABA: 원래 판정 공유·개별 수정, 옛 revision 부활 금지(Task1).
- v1~v5 확장 부분 실패·실제 사진/수동 기록 포함 DB: 원본 보존·업그레이드 롤백(Task1/4).
- 작은 화면·글자2배·키보드·AI 대기: 직접 체크/기록 사용 가능, 체크와 AI 클릭 독립(Task3/4).

## 파일 구성·인터페이스

- lib/features/analysis/analysis_models.dart: 종류·판정·요청 스냅샷·표시 상태·엄격 응답 검사.
- analysis_repository.dart / analysis_store.dart(part): getAnalysis/setAnalysisKind/beginAnalysis/publishAnalysis/finishAnalysis/interruptAnalyses/setAnalysisVerdict, 기존 DB 공유.
- analysis_gateway.dart / firebase_analysis_gateway.dart: AnalysisGateway.analyze(AnalysisInput) → Future<AnalysisResponse>; SDK 생성만 이 경계에 둔다.
- analysis_image.dart: 확정 파일 검증·회전 유지 PNG 파생본·2048/1536/1024px·4MiB 제한, 원본 수정 없음.
- analysis_coordinator.dart: UID 세대·취소·대기·결과 저장 재시도·수정/복원·변경 알림.
- analysis_widgets.dart: 사진 분석 영역·항목 판정/상세·종류 설정, 기존 타일 밖 배치.
- trip_repository.dart: 세 테이블 create/upgrade/forward만 추가. 기존 CRUD 유지.
- bootstrap.dart/app.dart/trip_workspace.dart: SDK/같은 FirebaseApp/Auth·UID 수명·화면 연결, AI 실패가 기본 앱 시작을 막지 않음.
- checklist_widgets.dart: 선택적 분석 종류 메뉴 콜백만 추가, 기존 체크 터치/의미 유지.
- test/analysis_*_test.dart, integration_test/analysis_test.dart: 실제 저장소·가짜 외부 경계·보존 회귀.
- docs/AI_ANALYSIS_STATUS.md, docs/FIREBASE_AI_SETUP.md 및 공통 문서: 수행 결과·설정/미검증 구분.

## Task 1: 모델·엄격 응답·SQLite 추가 전용 저장

**Interfaces:** AnalysisRepository가 UID/trip/stage별 Overview·Request를 제공하며 Coordinator/UI는 기존 여행 모델을 변경하지 않는다.

- [x] 원래/수정 분리·중복/누락/초과 응답·v5 전체 값/DDL 보존·UID 차단·revision ABA·여행 삭제 후 기록 보존 테스트 작성.
- [x] 새 시험을 실행해 미구현 실패 확인.
- [x] 모델·repository/store·v6 업그레이드 구현. publishAnalysis는 현재성 guard를 커밋 전 재검사한다.
- [x] 관련 시험 통과 후 기존 전체 시험 실행. 기존 버전 기대값은 최종 앱 v6에 맞추고 과거 부분 실패 시험은 유지.

## Task 2: Firebase SDK·전송 이미지·UID별 coordinator

**Interfaces:** analyze(AnalysisInput) → AnalysisResponse; 실제/가짜 Gateway 교체 가능. Coordinator는 한 세션의 요청·메모리 결과를 소유한다.

- [x] 중복 탭·취소/timeout/계정 전환·재분석 실패·저장 재시도 SDK0회·전송 크기/원본 보존 테스트 작성·실패 확인.
- [x] SDK 호환 버전 준비·소스/API 확인, App Check/Firebase Auth 연결. 직접 키/HTTP·자동 fallback 없음.
- [x] 이미지 변환·coordinator 구현. AI 사용 설정이 없거나 SDK 준비 실패여도 수동 기능 유지.
- [x] 관련 시험 통과·전체 회귀 확인. 실제 외부 생성은 호출하지 않음.

## Task 3: 블루·화이트 UI 연결

**Interfaces:** UID별 coordinator가 TripWorkspace에서 수명 관리되며 상세 이탈 시 해당 요청 채택 취소. 기존 canWrite에는 분석 대기를 추가하지 않는다.

- [x] 사진 분석·외부 전송 안내·종류 설정·원래 판정/수정/복원·큰 글자·저장 실패·체크 터치 독립 위젯 시험 작성·실패 확인.
- [x] 별도 분석 위젯과 기존 화면 최소 연결. 반대 단계/미완료 필터/기록 저장 콜백 유지.
- [x] 관련 화면 시험·전체 시험·정적 분석 통과 확인.

## Task 4: Android 보존·문서·최종 검토

- [x] 별도 시험 DB/사진으로 분석 요청~수정/복원·재연결·체크/기록 보존 통합 시험 추가.
- [x] 변경 Dart 포맷·정적 분석·전체 시험·Android debug 빌드.
- [x] SDK 기본 이미지로 별도 시험 AVD5556을 만들고 --no-uninstall·시험 DB/사진으로 분석1/사진1/기록2/복귀2 통합 시험. 최종 일반 앱 실행·hot restart·runtime 오류 확인. 실제 사용자 기기5554에는 설치/자료 접근하지 않음.
- [x] 2026-10-31 사용자가 PC 로컬 보존본 생성을 명시 승인했다. 기존5554의 v5 원본·콜드 부팅 후·v6 업데이트 후·재실행 후 보존본/기기 해시 검증 완료. 기존 전체 값/DDL/인덱스/sequence 일치. 실제 여행1·물품3 보존, 사진/기록0인 한계는 가상/native fixture 시험과 구분해 구현 보고에 기록함.
- [x] 새 구현/설정/검증 문서와 PROJECT_CONTEXT/AGENTS/README 갱신.
- [x] 독립 코드 리뷰 후 중요한 결함을 재현 시험→수정→회귀로 검증. 기존 변경을 섞어 커밋하지 않음.

계획 자체 검토: 설계 AI-01~10/AT-01~10을 네 작업에 연결했다. 최종 품목/정량 합격·실제 외부 호출·사진 포함 기록 확장은 별도 검증/후속 필수 경계로 남긴다.
