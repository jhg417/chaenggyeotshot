# 중요 물품 표시 구현·PC 검증

2026-11-15 · 사용자 승인 v0.1 · SQLite v12 · PROJECT_CONTEXT 1.44

기준은 [승인 설계](superpowers/specs/2026-11-15-important-items-design.md), [구현 계획](superpowers/plans/2026-11-15-important-items.md), [PROJECT_CONTEXT](../PROJECT_CONTEXT.md)의 FR-031/BR-041/AC-112~116과 [AGENTS](../AGENTS.md)다. 중요 물품 기능을 구현했고 이번 검증은 PC에서 수행했다. 기존 에뮬레이터·실물 앱의 자료는 읽거나 업데이트하지 않았다.

## 변경사항

1. 준비물 행의 빈 별/파란 별로 중요 표시를 지정·해제하며 출발·복귀에서 공유한다.
2. 현재 단계에서 중요하고 미완료인 물품만 먼저 보이고 나머지는 원래 ID 순서를 유지한다.
3. 저장 성공 후 표시하며, 실패는 원하는 값을 보존하고 결과 불명은 확인 후 같은 값으로 재시도한다.
4. SQLite v12에 중요 열 하나만 추가하고 두 체크·사진·AI·기록과 가져오기 정책을 보존한다.
5. 계정 전환의 프레임 사이 경합과 긴 목록의 사진 상세 펼침 유실을 재현·수정했다.

## 사용자 동작과 저장 경계

별표는 직접 완료 체크와 별도 48dp 버튼이다. 저장 중에는 해당 별표에 진행 표시를 하고 기존 저장 잠금으로 중복 조작을 막는다. 실패·미확인 안내와 ‘다시 저장’/‘저장 결과 확인’은 접힘 밖에 둔다. 작은 화면에서는 별표와 메뉴를 세로로 놓아 물품 이름 영역을 확보한다. 의미 레이블과 선택 상태는 색 없이도 구분된다.

전체/미완료 필터와 대상 수·진행률은 기존 단계 대상과 직접 체크를 사용한다. 중요 완료 항목은 우선 그룹에서 빠지며 출발 완료가 복귀 완료로 전파되지 않는다. 복귀 전용은 출발에서 빠지고 복귀 제외/재포함은 기존 중요 값과 체크를 유지한다. canonical items/targetItems·기록 position·동명 번호·분석/가져오기 순서는 정렬하지 않는다.

`setImportant`는 현재 값을 뒤집는 대신 원하는 bool을 저장한다. UID 소유권과 항목 소속을 확인하고, 트랜잭션 진입/커밋 전까지 원래 인증·화면 세대를 검사한다. 결과가 불명확하면 반대 값을 보내지 않으며, 종료된 쓰기의 현재 저장값을 명시적으로 읽고 원하는 값이면 추가 쓰기 없이 반영한다. 이전 요청의 커밋 영수증을 증명했다고 설명하지 않는다. 종료 후 메모리 요청을 자동 재전송하지 않는다.

## 주요 변경 파일

| 파일 | 변경 역할 |
|---|---|
| [모델](../lib/features/trips/trip_models.dart)·[저장소](../lib/features/trips/trip_repository.dart) | 독립 isImportant 기본 false, 열 하나만 갱신하는 소유권/세대 guard, v12 신규 생성과 순차 업그레이드 |
| [구조/자료 검사](../lib/features/storage/storage_database.dart)·[의미 구조 계약](../lib/features/storage/storage_schema_contract.dart) | 버전/열/기본값/CHECK 일치와 현재 준비물의 엄격한 정수0/1 읽기 |
| [상태](../lib/features/trips/trip_detail_controller.dart)·[화면 연결](../lib/features/trips/trip_workspace.dart)·[행](../lib/features/trips/checklist_widgets.dart) | 표시용 정렬·실패 초안·저장 결과 확인·기존 AuthGate 세대 연결·독립 별표·행 ID 대응 |
| [복귀 검토](../lib/features/trips/return_review_store.dart)·[단일 기록](../lib/features/records/record_evidence_store.dart)·[묶음 기록](../lib/features/bundles/bundle_record_store.dart) | snapshot fingerprint에서 중요 열만 제외. 다른 속성/두 체크/사진/판정의 기존 감지는 유지 |
| [기록 읽기](../lib/features/records/inspection_record_store.dart)·[자유 사진 UI](../lib/features/open_items/open_widgets.dart)·[묶음 사진 UI](../lib/features/bundles/bundle_widgets.dart) | 기록의 명시적 별표 미기록 호환, 항목·단계·분석별 펼침 상태 보존 |

기존 시험의 최종 DB 기대값을 12로 갱신했다. 구형 fixture의 값/DDL 비교는 `pre_importance_snapshot.dart`에서 **승인된 중요 열 정의 하나만** 투영 밖으로 빼고 모든 기존 필드를 비교한다. 새 열의 기본값/제약·오류 값·롤백은 전용 v12 시험이 검사한다. 구형 fixture 버전이나 실패 후 롤백 버전은 변경하지 않았다.

## 데이터·기존 기능 보존 확인

- 별도 PC v11 fixture의 앱31테이블과 Android 보조1테이블에서 기존 값/ID/UID·DDL/인덱스·시퀀스를 비교했다. packing_items는 새 열을 제외한 모든 기존 값을 비교하며, 나머지 테이블의 값·DDL은 동일하다. 합성 사진 파일 바이트도 동일하다.
- v12는 앱 테이블을 추가하지 않는다. `is_important INTEGER NOT NULL DEFAULT 0 CHECK(is_important IN (0,1))`만 추가하며 기존 행은 0이다. ALTER 후 고장 주입은 열과 버전을 함께 롤백했다. CHECK 누락/현재 오류 값은 보호 상태로 처리한다.
- 기록format0~3에는 중요 표시를 저장하지 않는다. 기록 decoder의 알려진 미기록 경로에서만 내부 false를 사용하며, 현재 packing_items의 누락/오류를 false로 숨기지 않는다. 기존 기록의 순서·사진 사본·원래/수정 판정은 불변이다.
- 수동/복귀 전용/발견 추가와 가져온 새 준비물은 중요=false다. 가져오기는 이름·수량·메모 세 값과 기존 영수증 계약만 유지하고 원본 별표 변경을 재검토 조건으로 추가하지 않는다.
- 이름·수량·메모·두 체크·복귀 대상 조작은 중요 값을 유지한다. 중요 값만 바뀌면 분석 프로필/revision·유효 판정·복귀 체크 초안과 준비된 단일/묶음/자유 기록 저장이 유지된다.

실제 사용자 DB/사진을 PC fixture로 사용하지 않았다. 따라서 이번의 ‘보존 확인’은 합성·별도 시험 DB와 원래 소스/설정 비교이며, 실제 기기 v11→v12 업그레이드 보존 시험을 수행한 것으로 확대하지 않는다. DB 초기화·앱 제거·자동 복원은 하지 않았다.

## 실제 수행한 검증

명령은 저장소의 기존 locked Flutter wrapper와 SDK를 사용했다. 로그·시작 파일 보존본·렌더는 Git 제외 `work/important-items-implementation-2026-11-15/`에 있다.

| 실제 명령/확인 | 결과 |
|---|---|
| `flutter test --no-pub --concurrency=2 --timeout=75s --reporter=expanded` | **613개 통과**, 외부 v4 보존본 조건부1개 건너뜀, 종료0. `tests-final.log` |
| `flutter analyze --no-pub` | 문제0개, 종료0. `analyze-final.log` |
| `dart format` (이번 변경43개 Dart 경로) | 최종43개 파일 변경0, `format.log`. 최종 비변경 확인도 같은 경로 목록에 수행 |
| 기존 마이그레이션/저장 관련12파일 | 78개 통과/조건부1개 제외. 중요 열 추가를 제외한 과거 계약 비교 유지 |
| 신규 저장/마이그레이션·controller·UI | 8+6+7개 통과. 결과 불명·저장 실패·중복·조회 역전·A→B→A·덮인 창 포함 |
| 묶음/자유 기록 및 긴 목록 | 기록2개·50항목 목록1개 통과. 모델 생성 대신 합성 판정 주입, 실제 AI0회 |
| PC 합성 Flutter 렌더 | 1개 통과·저장/대기/실패412px와 320px/글자200% PNG4장 확인. 렌더 전용 한국어 글꼴을 명시했으며 제품 테마는 변경하지 않음 |
| PC 전용 실행/hot reload | 직접 Dart Flutter 도구에 `--device-id=flutter-tester` 전달. 실제 machine deviceId 일치·hot reload 성공·오류 이벤트0·종료0, `host-result.json`. 합성 행 전용 진입점으로 DB/Auth/Firebase를 실행하지 않음 |
| 정상 Android debug APK | 아래 명령 성공·종료0, `build-final.log`. 정상 bootstrap/중요 열 포함·검증용 host 진입점 제외도 APK에서 확인 |

```text
flutter build apk --debug --no-pub --target-platform=android-arm64,android-x64 --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false
```

APK는 `build/app/outputs/flutter-apk/app-debug.apk`다. 기존 Firebase 설정으로 빌드한 것이며 실제 AI 연결/요청 성공 시험이 아니다. 기존 Firebase 플러그인의 향후 Kotlin Gradle 전환 안내는 남아 있다. 새 패키지나 Android 설정을 바꾸지 않았다.

### 발견한 실패와 독립 리뷰

초기 전체 실행은 587개 통과·20개 실패·조건부1개 제외였다. 실패는 v11 기대값과 새 열을 포함한 기존 전체 행/DDL 비교에서 발생했다. 승인된 새 열만 분리한 뒤 기존 값/제약 비교와 신규 v12 검사를 모두 통과시켰다. 초기에 시험 helper의 의미 핸들 정리/스피너 대기와 lint2개도 보완했다. 제품의 임의 대기나 데이터 삭제로 해결하지 않았다.

독립 코드 리뷰의 P2 두 건은 다음과 같이 실패를 재현하고 수정했다.

1. 인증 이벤트를 전달한 뒤 다음 화면 프레임 전에 대기 저장을 끝내면 옛 요청이 허용되던 경합: 기존 AuthGate의 `isSessionCurrent`를 detail controller까지 전달했다. 프레임을 그리기 전에 DB 결과를 확인하는 시험이 실패→통과했다.
2. 긴 목록 아래에서 사진 상세를 펼친 항목을 별표로 위로 옮기면 화면 밖 재생성 때 접히던 문제: 행 키/인덱스에 더해 항목·단계·분석별 PageStorageKey를 추가했다. 50항목에서 실제 제거/재생성 후 펼침 복원을 확인했다.

추가 중요 지적이나 미해결 리뷰 항목은 없다. 최종 전체 시험은 두 수정 이후 수행했다.

## 작업 경계·보류

시작 전 기존306개 경로의 상태와 사본을 보존했다. 기존 사용자 변경을 포함한 기능 브랜치에서 작업했고 커밋/푸시는 하지 않았다. 인증 진입점·공통 테마·Android/아이콘·의존성 관련35개 경로는 바이트가 동일하다. 이번 제품 변경은 위 저장/상태/행/사진 펼침 경계13개 Dart 파일과 관련 시험·기준 문서다.

실물 점검·Android 자동 통합·실제 사용자 기기 v12 업데이트·TalkBack 실사용·실제 AI·사진 품질 시험은 계속 보류했다. 이번 APK를 에뮬레이터/휴대전화에 설치하지 않았으므로 기존 설치 앱은 그대로다. 장래 기기 업데이트/통합 시험은 보존본·동일 서명·제거 없는 업데이트·별도 시험 DB·`--no-uninstall` 절차를 따른다.
