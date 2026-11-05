# 오류·복구 권장 A 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development. 기존 변경을 보존하고 승인 범위를 검증까지 수행한다.

**Goal:** 사진 누락·공간 부족·DB 이상을 구분하고 초기화/중단 표식과 재시작 보호·명시적 확인/재시도를 제공한다.
**Architecture:** 공통 저장 상태와 작은 앱 전용 표식을 기존 SQLite/사진/기록 경계에 연결한다. v10/31테이블과 기존 파일·UID/세대/영수증·원본/수정/직접 체크를 유지한다.
**Tech Stack:** 기존 Flutter/Dart·sqflite·Dart 파일/경로·기본 상태 관리/Navigator. 새 패키지/DB버전/서버 없음.
**Spec:** ../specs/2026-11-02-storage-recovery-design.md ER-01~09 (사용자 권장A 구현 승인)

## 변경사항 (5줄)
1. 파일 누락/공간 부족/DB 접근·손상 의심/저장 결과 미확인을 구분한다.
2. 표식을 저장소 작업 전에 게시하고 중단/보호 상태를 재시작 뒤 확인한다.
3. 실패 입력/기존 값·사진/체크/기록과 SDK0회 저장 재시도를 유지한다.
4. 저장/정리 보호 및 명시적 검사·기존 성공 채택/취소 뒤 재개 경로를 연결한다.
5. 기존 화면의 안내/재시도만 최소 보완하고 v10 구조/자료를 보존한다.

## 제안 (5줄 이내)
1. 새 제품 정책은 추가하지 않고 승인된 A만 구현한다.
2. 앱 내 백업/가져오기·자동 복원/DB 초기화·앱 제거는 하지 않는다.
3. 실제 사진 품질/외부AI/메일 시험은 계속 보류한다.

## Global Constraints

- v10/31테이블 값/DDL/인덱스/시퀀스·원본사진/독립기록파일과 UID/ID 보존. 새 표식은 DB/사진 정리 밖 앱 전용 경로.
- 기본 모델·1~3장/자유20대상·파생1536/1024·직접 체크 독립·원본/수정·불변 기록 정책 유지.
- 코드·SQL/인자/원시 예외·UID·토큰·사용자 사진을 로그/커밋에 넣지 않음. 같은 영수증 재시도·SDK0회 유지.
- 기존 feature 체크아웃과 미커밋 변경을 시작 사본/해시로 보존. Git staging/commit/push/worktree생성 없음.
- 테스트 먼저 실패→구현→통과. Flutter 도구는 work/multi-photo-implementation/run_flutter_locked.ps1 사용, 설치 SDK lockfile 때문에 필요한 샌드박스 권한 사용. 로그 work/storage-recovery-implementation.
- Android는 별도DB/합성사진/모의AI·--no-uninstall. 실제 자료는 기존 승인 PC 로컬 보존 범위에서만 업데이트 전후 비교.

## Review Focus

- 정상 입력 거부/UID·사진 변경/사용자 취소를 손상으로 오인하거나 다른 성공이 보호 표식을 지우는가.
- 표식 선행 게시 실패·미지원/누락/0바이트 DB·원인 기록 실패·커밋 후 정상 표식 실패에서 초기화/중복이 없는가.
- 이미 성공/원래 요청 취소/계정 전환 뒤 재개가 영구 잠금·자동 재실행·다른 UID 노출을 만들지 않는가.
- 보호 중 참조 조회가 성공해도 cleanup0회이고, in-flight DB/파일 lease 잠금 순서가 교착하지 않는가.
- 현재/기록 사진 누락을 부재 판정/기록 소급 변경으로 바꾸지 않고, 받은 AI 응답은 유효 맥락에서 저장만 재시도하는가.

### Task 1: 공통 오류·표식·SQLite 보호

**Own:** 새 lib/features/storage/*(UI 제외), lib/features/trips/trip_repository.dart, test/storage_failure_test.dart/storage_health_test.dart/storage_database_test.dart/storage_marker_test.dart.
**Interfaces:** StorageFailure/분류·메시지/원시예외 미노출, StorageHealth(ChangeNotifier)/표식/진입 카운터·검사/명시 재개, repository.storageHealth 및 recheckStorage. 정확한 API는 work/storage-recovery-implementation/api.md에 먼저 공유한다.

- [x] 구조화 오류 분류/null/확장 코드·표식 중단/경로·작업 전 기록/카운터·업무거부·재시작·커밋 확인/결과불명 시험을 먼저 실패시킨다.
- [x] 공통 repository 조회/트랜잭션/변경이 보호를 우회하지 않게 연결한다. 기존 파일을 신규 DB로 오인하지 않으며 정상 v1~9 마이그레이션은 유지한다.
- [x] 읽기 검사에 integrity/FK·버전/31구조·기존 DTO/전체 참조를 사용하고 raw DB repair/초기화/자동 다운그레이드는 하지 않는다.
- [x] 별도 v10 원본31 전체 값/DDL/시퀀스 보존·지원/미지원 시작·원래 요청 없는 재개 시험/분석을 실행한다.

### Task 2: 사진 IO·coordinator·독립 기록 경계

**Own:** photos/photo_file_store.dart/photo_models.dart/photo_coordinator.dart; analysis/analysis_image.dart/analysis_coordinator.dart; bundles/bundle_coordinator.dart; open_items/open_coordinator.dart; records/record_evidence_files.dart/record_evidence_coordinator.dart/record_evidence_models.dart 및 새 관련 시험.
**Interfaces:** Task1 StorageHealth를 기존 파일/사진 coordinator에 선택적 연결하되 production root에서 같은 인스턴스를 전달. typed StorageFailure 원인을 기존 PhotoFailure/AnalysisFailure와 호환 보존. UI 담당에 메시지/재읽기 API를 공유한다.

- [x] 사진 누락/권한/공간 부족·분석 준비SDK0회·저장만 재시도·보호 중 cleanup/게시0회·in-flight lease 보존 시험을 먼저 실패시킨다.
- [x] 현재/기록 파일 원인 보존, 보호 상태와 기존 busy/세대/미저장 응답 경계를 연결한다. 사진 원본/metadata/기록/AI 판정 자체는 재작성하지 않는다.
- [x] 기존 source/copy/publication 잠금 순서와 같은 요청/장별 사본 토큰·모든 UID 보호를 유지하고 관련 회귀를 실행한다.

### Task 3: 기존 오류 UI·등록/기록·읽기 상태

**Own:** photos/photo_widgets.dart, bundles/bundle_widgets.dart, open_items/open_widgets.dart, records/record_evidence_widgets.dart/save_record_dialog.dart/record_controller.dart, trips/registration_dialog.dart/trip_controller.dart/trip_detail_controller.dart 및 관련 새 위젯 시험.
**Interfaces:** Task1 typed 오류/건강 상태 + Task2 파일 원인. 현재/기록 사진 자리의 번호별 다시 읽기·사진 편집, 실패 입력/기존값·저장 결과 불명/목록확인. Root는 bootstrap/app/trip_workspace/공통배너를 담당한다.

- [x] 누락 번호/다시 읽기·기록 불변·큰글자/키보드·공간 부족 입력 유지·불명확한 신규 등록 무단 재시도 금지·기존 성공/취소 재개 시험을 먼저 실패시킨다.
- [x] 기존 색/레이아웃/핵심버튼을 유지해 원인/최소행동을 연결한다. 성공한 조회와 빈 목록/실패한 조회를 구분한다.
- [x] 직접 체크/독립 단계·기록/등록 회귀·정적 분석을 실행한다.

### Task 4: 시작 오류·공통 배너·검증 통합(root)

**Own:** lib/bootstrap.dart, lib/app.dart, lib/features/trips/trip_workspace.dart, 새 storage/storage_widgets.dart, integration_test/storage_recovery_test.dart 및 통합 시험.

- [x] DB 시작 실패가 인터넷 오류로 표시되지 않고 상태 다시 확인/정상 사용 재개·UID 캐시 경계가 유지되는 시험을 먼저 실패시킨다.
- [x] production DB/파일/화면을 같은 StorageHealth로 연결한다. 인증 방식/설정/여행 UI·SQLite스키마는 유지한다.
- [x] 관련 위젯/상태·전체 모의 회귀/포맷/분석·독립 리뷰를 수행하고 중요한 결함을 회귀 시험으로 해결한다.
- [x] 별도DB native --no-uninstall·일반APK 빌드/보존업데이트·hot restart/runtime 확인을 수행한다.
- [x] 문서/승인 상태/실제 결과/미검증·태스크 차이/데이터 보존 근거를 기록한다. 품질시험 보류·실제AI0회 유지.

## 완료 검증

2026-11-02: 전체492개 통과·조건부1개 제외, Android 별도 DB2개 통과, 분석/포맷/일반 APK·업데이트·hot restart·기존 자료 전후 동일 확인. 상세 실제 수행·보존·제한은 [구현 보고](../../STORAGE_RECOVERY_STATUS.md)를 따른다. 사진 품질 보류·실제AI0회·초기화/제거/자동복원 없음.
