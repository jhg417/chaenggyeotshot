# 이전 여행 준비물 가져오기 구현·PC 검증

2026-11-14 · 사용자 승인 v0.1 · SQLite v11

기준은 [승인 설계](superpowers/specs/2026-11-14-trip-item-import-design.md), [구현 계획](superpowers/plans/2026-11-14-trip-item-import.md), [PROJECT_CONTEXT](../PROJECT_CONTEXT.md) 1.43과 [AGENTS](../AGENTS.md)다.

## 변경사항

1. 여행 만들기에서 이전 여행·준비물을 골라 이름·수량·메모를 함께 가져온다.
2. 복사본은 새 ID의 일반 준비물이며 두 체크 미완료·복귀 대상으로 시작한다.
3. 여행과 준비물을 한 번에 저장하고 같은 요청의 결과를 확인해 중복을 막는다.
4. SQLite v11은 저장 확인용 테이블 1개를 추가하고 기존 앱 30테이블과 사진·판정·기록을 보존한다.
5. 취소·원본 변경·저장 실패·결과 불명·계정 전환·작은 화면 처리를 PC에서 검증한다.

## 사용자 동선과 코드

`여행 만들기 → 이전 여행에서 가져오기 → 원본 여행 → 준비물 선택 → 선택한 N개 사용 → N개 가져와 여행 만들기` 순서로 이용한다. 가져오기 없이 기존 ‘저장’도 사용할 수 있다. 원본의 복귀 전용 항목은 새 여행의 일반 준비물로 생성한다.

| 파일 | 역할 |
|---|---|
| [trip_create_dialog.dart](../lib/features/trips/trip_create_dialog.dart)·[trip_import_picker.dart](../lib/features/trips/trip_import_picker.dart) | 이름·선택 초안, 동명 구별, 원본 재조회, 실패/결과 확인, 큰 화면/작은 화면 배치 |
| [trip_controller.dart](../lib/features/trips/trip_controller.dart)·[trip_workspace.dart](../lib/features/trips/trip_workspace.dart) | 실제 생성 진입·성공 뒤 상세 이동, UID·세대·중복 제출·늦은 응답 경계 |
| [모델](../lib/features/trips/trip_import_models.dart)·[인터페이스](../lib/features/trips/trip_import_repository.dart)·[저장](../lib/features/trips/trip_import_store.dart) | 불변 선택·요청, 원본 검증, 원자 생성, 결과 확인과 삭제 상태 |
| [trip_repository.dart](../lib/features/trips/trip_repository.dart)·[구조 검사](../lib/features/storage/storage_database.dart)·[구조 계약](../lib/features/storage/storage_schema_contract.dart) | v11 초기 생성/순차 업그레이드·기존 `_run`/StorageHealth·확인 행 내용 검사 |

## 보존과 재시도

선택 원본 ID와 이름·수량·메모를 같은 트랜잭션에서 다시 확인한다. 원본 체크·복귀 대상·선택 밖 변화는 복사를 막는 조건으로 확대하지 않는다. 같은 요청은 저장 결과 확인 행부터 읽어 최초 여행의 현재 상태를 반환한다. 새 여행 삭제 후에는 요청의 최소 키와 deleted 상태를 유지하고 보관 payload를 비운다.

기존 데이터는 별도 PC 시험 DB에서 값/ID·DDL·인덱스·시퀀스를 비교한다. v10 보존 fixture는 앱 30테이블과 Android 보조 `android_metadata` 1개를 포함한다. v11은 앱 31테이블과 플랫폼 보조 테이블을 구분한다. 마이그레이션 보존 fixture의 자유 품목 JSON 일부는 SQL-valid 합성 payload이며 실제 인식 품질의 검증 자료로 사용하지 않는다.

UI가 원본을 읽는 중 저장소 보호 상태에 들어가면 ‘자료 검사·다시 불러오기’의 명시적 행동에서 기존 검사/재개 절차를 거친다. 자료 상태 검사가 성공한 뒤 같은 초안을 이어간다.

사진 복구 등 임시 화면이 생성창을 덮은 동안 저장이 완료되면 자기 창의 결과와 잠금 상태를 정리한다. 생성된 Trip을 보관해 입력을 잠그고, 임시 화면을 닫은 뒤 ‘저장한 여행 열기’로 같은 여행을 연다. 이 예외 동작은 구현 중 정했으며, 현재 최상단 창만 닫는 내비게이션 경계를 지키기 위한 처리다. 원본 읽기도 자기 route가 활성인 동안 결과를 유지하며 UID·작업 세대나 원래 route가 폐기된 응답은 반영하지 않는다.

## 실제 수행한 검증

검증 로그와 시작 전 파일 보존본은 Git 제외 경로 `work/trip-import-implementation-2026-11-14/`에 있다. Flutter 명령은 기존 `work/multi-photo-implementation/run_flutter_locked.ps1`을 통해 같은 SDK와 named mutex를 사용했다.

| 확인 | 실제 수행 내용 |
|---|---|
| 시작 실패 재현 | 최신 버전 11 기대/현재 10, 새 생성 진입 부재, 미구현 저장 경로를 PC에서 확인 |
| 저장·마이그레이션 | 신규 18개 통과, 기존 저장 관련 46개 통과. 원본 선택·소유권·동시 요청·영수증 우선·삭제·롤백·v10 파일 보존 포함 |
| 실제 앱 연결 | 실제 SQLite를 연결한 앱에서 선택→생성→새 체크 미완료→원본 보존→뒤로를 확인하고 A→B→A 대기 요청 저장 차단을 확인 |
| UI 복구 보완 | 보호 상태에서 빈 여행의 결과 확인이 막히는 실패와, 임시 화면에 덮인 채 저장/조회가 끝나 잠기는 실패를 재현한 뒤 수정·회귀 확인 |
| 화면 렌더 | 합성 예제 자료로 생성·원본 여행 선택·물품 선택·선택 확정·320px/200%/키보드·덮임 뒤 저장 결과 화면 6장 생성 및 실제 이미지 확인 |
| 기존 파일 확인 | Android 설정·로고·패키지의 기존 31개 경로가 시작 전 상태와 일치 |

### 최종 명령과 결과

| 명령 | 결과 |
|---|---|
| `flutter test --no-pub --concurrency=2 --timeout=75s --reporter=expanded` | **589개 통과**, 외부 v4 보존본이 필요한 1개 건너뜀. 종료 0, `tests-verified.log` |
| `flutter analyze --no-pub` | 프로젝트 전체 문제 0개. 종료 0, `analyze-verified.log` |
| `dart format --output=none --set-exit-if-changed` (변경 Dart 파일) | 34개 파일 모두 포맷 일치 |
| `flutter build apk --debug --no-pub --target-platform=android-arm64,android-x64 --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false` | Android debug APK 빌드 성공. 종료 0, `build-verified.log`. 기존 설정을 사용한 빌드이며 AI 요청 실행을 포함하지 않음 |
| `flutter --show-test-device run --no-pub --machine -d flutter-tester --target work/trip-import-implementation-2026-11-14/host_preview.dart` | 당시 PC 호스트 실행/hot reload로 기록했으나, **2026-11-15 확인에서 대상 지정 오류가 드러났다. PC 호스트 실행 근거로 사용하지 않는다.** 검증용 앱이 에뮬레이터에 설치된 경위와 복구는 아래 정정 참조. 기존 명령·로그는 이력으로 보존 |

APK는 `build/app/outputs/flutter-apk/app-debug.apk`에 생성됐다. 빌드에는 기존 Firebase 플러그인 4개의 향후 Kotlin Gradle 플러그인 전환 안내가 출력됐다.

당시 호스트로 분류한 실행에서는 `host_reload.py`가 Flutter machine 프로토콜의 `app.restart(fullRestart=false)`와 `app.stop`을 호출했다. 검증용 생성창은 실제 인증·저장소를 연결하지 않는 별도 진입점이다. 그러나 실제 `app.start.params.deviceId`를 검사하지 않아 실행 대상을 잘못 판정했다.

**2026-11-15 정정:** PowerShell wrapper가 짧은 `-d`를 자체 `Debug` 옵션으로 소비했다. `flutter-tester`를 지정했다는 당시 판단은 잘못됐고, 실제 에뮬레이터에 검증용 APK가 설치돼 정상 앱 대신 모의 ‘여행 만들기’ 화면만 열렸다. 정상 진입점 재빌드·제거 없는 업데이트와 실제 v10→v11 기존 자료 보존을 [에뮬레이터 복구 보고](EMULATOR_PREVIEW_RECOVERY_STATUS.md)에서 확인했다. 위 PC 단위/화면 시험·정적 분석 결과와 이 잘못된 런타임 대상 판단을 구분한다.

UI 신규 26개에는 임시 화면 뒤 완료 처리와 원래 route 제거가 포함된다. 저장·마이그레이션 신규 18개, controller 6개와 실제 앱 연결 3개를 포함하며 위 전체 589개에 중복 없이 집계돼 있다. 기존 Android 통합 시험 파일 7개의 최신 버전 기대는 11로 갱신했으며 Android 통합 실행은 이번에 수행하지 않았다.

### PC 합성 사진 시험의 대기 보완

초기 전체 시험은 580개 통과/1개 건너뜀이었고, 후속 UI 보완 후 전체 실행은 병렬·직렬 각각 같은 합성 큰 사진 시험 한 건이 준비 작업의 대기 상한에 도달했다. 같은 시험의 단독 실행은 통과했다. 원래 사진 제품 코드·공통 대기 helper·해당 시험 파일은 진단 시점까지 시작 전과 바이트가 같았다.

시험의 큰 PNG 3장에 대한 준비·선택·확정을 하나의 300프레임 대기에서 수행하던 부분을 각각의 기존 `pumpStorageOperation`으로 분리했다. 픽셀 크기·원본 바이트·ID·순서 assertions와 공통 helper는 보존했다. 계측 복사본은 정상 누적 완료가 239~241프레임/약 1.58초였으며, 실패 순간의 정확한 디코딩 단계까지 재현한 것은 아니다.

수정 후 사진 시험 파일 7개, 선행 파일 포함 78개와 최종 전체 589개가 통과했다. 이 보완은 합성 입력을 쓰는 PC 회귀의 기다림 처리이며 실제 인식 품질 시험과 구분한다. `gallery-debug-report.md`와 관련 로그는 같은 Git 제외 work 경로에 있다.

### 리뷰와 기존 변경 보존

독립 저장 리뷰와 최종 광범위 리뷰를 수행했다. 빈 여행의 결과 불명 뒤 보호 검사 누락, 임시 화면 아래에서 작업이 끝날 때 창이 잠기는 P2를 실제 실패 시험으로 확인하고 보완했다. 보완 후 범위 재검토에서 추가 P1/P2가 없었다.

작업 시작 시 사용자 미커밋 변경을 포함한 파일 보존본과 해시를 만들었다. 인증·사진·분석·묶음·기록·공통 테마/앱·Android·로고·의존성과 공통 시험 helper의 기존 80개 경로는 내용이 동일하다. Git 커밋/푸시는 이번 작업에 포함되지 않는다.

## 보류·미검증

실물 휴대전화의 카메라/갤러리·TalkBack·설치 업데이트, 실제 AI 호출과 사진 인식 품질 시험은 계속 보류했다. 단위/화면 시험에는 모의 계정·별도 SQLite DB·합성 파일을 사용했다. 에뮬레이터를 사용하지 않으려던 의도와 달리 위 검증용 APK가 설치됐으므로, 당시 작업 전체를 ‘에뮬레이터 미접근’으로 설명할 수 없다. 2026-11-15에는 해당 문제 복구를 위해 기존 승인된 로컬 보존 절차로 에뮬레이터 DB·사진을 전후 비교했다. 실물 휴대전화 자료에는 접근하지 않았다.
