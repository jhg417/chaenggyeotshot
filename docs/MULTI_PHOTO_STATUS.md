# 여러 장 사진·묶음 분석 구현/검증 보고

2026-11-01 · 승인 설계 v0.1 MP-01~12 · SQLite v9 · 호스트/Android·일반 앱·실제 자료 보존 확인

후속 실사진 측정: 제공 사진3장을3회 묶음 분석해 평균21.560초·매회18/18 존재 판정/묶음6/6 일치를 확인했다. 실제23테이블/사진5개 보존과 일반 앱 복원도 확인했다. [실측 결과·한계](MULTI_PHOTO_TRIAL_STATUS.md)를 참조한다. 아래 실제 AI0회/미검증 설명은 해당 기능/UI 구현 당시 상태이며 후속 실측과 구분한다.

추가 [근거 길이 비교](SHORT_REASON_TRIAL_STATUS.md): 모델/해상도/6144상한을 유지한 기존/40~60자 지시 각3회에서 판정은 일치했으나 속도 개선 근거가 부족해 기본값을 유지했다. 기존 자료 보존·일반 앱 복원도 확인했다.

추가 [2048/1536px 비교](RESOLUTION_TRIAL_STATUS.md): 모델/기존 근거 지시를 유지한 실사진 각3회에서 평균23.813→14.421초·판정 유지/용량40.9% 감소를 확인했다.1536px는 아직 시험 후보로 두며 제품 기본2048px와 기존 자료는 유지한다.

후속 사용자 승인으로 분석용 PNG 긴 변 최대1536px를 기본값에 적용했다. [적용·검증](ANALYSIS_IMAGE_DEFAULT_STATUS.md)을 참조한다. 아래 기본2048/1536미적용 설명과 속도는 해당 시험/구현 당시 이력이며 현재 기본값과 구분한다.

## 사진 UI 추가 검증 · 2026-11-01

변경사항:
- 편집 사진은 원본 비율로 전체를 표시하고, 세로 사진은 화면에 맞는 높이 안에 넣는다. 탭 확대와 현재 사진 썸네일의 전체 표시도 유지한다.
- 촬영 환경·개인정보·저장/직접 체크 안내를 편집 전 별도 안내창으로 옮겼다. 안내에서 취소하면 기존 사진을 유지한다.
- 저장소·인증·AI·DB 구조·사진 원본·체크·기록 정책은 변경하지 않았다. 제품 코드 변경은 bundle_widgets.dart뿐이다.

제안: 새 정책·패키지 제안 없음.

| 검증 | 실제 수행·결과 |
|---|---|
| 변경 파일 포맷 | SDK Dart의 `format lib/features/bundles/bundle_widgets.dart test/bundle_photo_preview_test.dart test/bundle_workspace_test.dart integration_test/multi_photo_flow_test.dart`, 최종 변경0 |
| 관련 화면 | `./work/multi-photo-implementation/run_flutter_locked.ps1 test --no-pub --concurrency=1 --timeout=60s --reporter=expanded test/bundle_photo_preview_test.dart test/bundle_workspace_test.dart test/bundle_widgets_test.dart test/blue_white_ui_test.dart test/photo_ui_test.dart`, **9개 통과**. 가로/세로/정사각 비율·높이 제한,320px/글자2배/키보드260px, 선행 안내/취소·사진 확정·출발 생성/복귀 체크/인증 경계 포함 |
| Android | 같은 runner의 `test --no-pub --no-uninstall --device-id=emulator-5556 --reporter=expanded --timeout=120s integration_test/multi_photo_flow_test.dart`, **1개 통과**. 기존 별도 시험 AVD/시험 DB·합성3장·AI 모의 응답 사용, 원본 비율/안내→편집→출발→복귀 흐름. APK 빌드 성공, 합성 화면2장 육안 확인 |
| 정적 분석 | 같은 runner의 `analyze --no-pub`, **No issues found** |
| 현재 사용자 앱 | emulator-5554 CLI attach 후 `r`: **1개 라이브러리/680ms 핫 리로드**, `d`로 연결만 종료. 사용자 사진 선택·확정/취소·체크·기록 저장은 누르지 않았으며 현재 사진 접근성 항목3개를 읽기 전용으로 확인 |
| 보존·한계 | 실제 사용자 DB/사진 파일 수정·초기화·앱 제거·시험 APK 설치 없음. 이번 UI 작업에서 사용자 DB 바이트 재비교·일반 APK 재설치·전체 호스트 회귀·실제 AI 요청은 수행하지 않음. 아래326개/Android14개·실제 자료 비교는 직전 묶음 구현 검증이며 이번9개/1개와 구분 |

로그·합성 화면은 Git 제외 `work/photo-preview-ui/`에 둔다. 최초 회귀는 선행 안내 부재와 과도한 세로 미리보기 높이로 실패했고 보완 후 통과했다. 시험 정리의 비동기 대기는 화면 흐름 종료까지 기다리도록 시험에서 수정했다. 기존 KGP 이행 경고는 유지되며 관련 의존성/설정은 바꾸지 않았다.

이후 내용은 위 UI 조정 전의 여러 장 기능 전체 구현 검증이다.

변경사항:
- 기존 자료를 유지하는 v9에서 출발·복귀 각각 최대3장을 편집·확정하고 한 요청으로 분석한다.
- 같은 종류는 후보 하나로 모으며 수량을 직접 확인한 뒤 추가한다.
- 사진별 원래 AI·원래 묶음 판정·사용자 수정·직접 체크를 구분한다.
- 기록은 장별 독립 사진과 항목별 원래 출처를 보관한다.

제안:
- 실제 Gemini 묶음 속도·정확도와 실물 휴대폰 다중 선택 시험은 별도 확인한다.
- 이번 코드 검증에 과거 단일 사진의 속도·정확도 수치를 재사용하지 않는다.

[승인 설계](superpowers/specs/2026-10-31-multi-photo-bundle-design.md)와 [구현 계획](superpowers/plans/2026-11-01-multi-photo-bundle.md)을 따른다. 실제 수행 검증과 미검증을 아래에서 구분하며 로그/보존본은 Git 제외 work/multi-photo-implementation에 둔다.

## 현재 확인한 검증

| 대상 | 실제 결과 |
|---|---|
| 기준 소스94e43b7 | 직전 체크포인트의 전체272개 통과/조건부1개와 정적 분석 정상. 코드 동일성 확인 후 작업 시작 |
| 새 묶음 저장/판정 | 새16개 포함 관련63개 통과/조건부1개. UID·순서·빈 set·영수증·수량/중복·스냅샷·원래/수정 분리와 v8 fixture14테이블 전체 값/DDL/인덱스/시퀀스 보존/DDL 롤백 |
| 저장 계층 독립 검토 | 호출자 가변 목록 경합P1 재현→입력 불변 복사 수정→회귀 통과, 재검토 명세/품질 통과·열린 발견0 |
| 기록 저장/파일/화면 | 신규12개+기존38개, 총50개 통과. 혼합 분석 출처13항목/사진별39근거,3독립 복사, 연속 실패 제외 선택, 여행 삭제 후 기록 유지·영수증·다른UID 파일 보호 포함 |
| 신규 UI/SDK/통합 | 관련126개와 최종 검토 수정42개 통과. 입력 복구/취소·로컬 재저장SDK0·수량/중복·320px/2배 글자·출발 생성→복귀 체크 및 프레임 전 A→B→A 포함 |
| 최종 전체 호스트 | `./work/multi-photo-implementation/run_flutter_locked.ps1 test --no-pub --concurrency=1 --timeout=60s --reporter=expanded` **326개 통과/조건부1개 건너뜀**(기존272+신규54). full-host-complete.log. 처음316/수정 후323개 통과는 중간 결과이며 최종326과 구분 |
| 최종 정적 분석 | 같은 runner의 `analyze --no-pub`: **No issues found**, final-analyze-current.log |
| 새 Android | `test --no-pub --no-uninstall --device-id=emulator-5556 --reporter=expanded --timeout=120s integration_test/multi_photo_bundle_test.dart`: **2개 통과**, v8전체14테이블/파일 보존·3독립 기록 복사/원본 삭제 후 조회·번호 사진 확대. multi_photo_flow_test.dart: **1개 통과**, 서로 다른 합성3장 편집→SDK모의1회/단계→수량 직접 확인→목록→복귀 직접 체크→인증 차단. 마지막 데이터 경계 보완 뒤 흐름1개 재확인 |
| 기존 Android 회귀 | 같은 --no-uninstall/별도DB 옵션으로 departure_discovery2·analysis1·return_review1·return_checklist2·inspection_record2·photo_input1·record_evidence2 **11개 통과**. 새3개와 합쳐 고유14개이며 반복 실행은 중복 집계하지 않음 |
| 일반 APK/실행 | `build apk --debug --no-pub --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true` 성공. 원래 emulator-5554에 `adb install -r`/일반 실행 성공, CLI attach 후 **hot restart1,484ms**. 기존 KGP 이행 안내는 빌드 경고로 남고 새 의존성/설정 변경은 없음 |
| 실제 앱/UI | 캐시된 로그인 복원/여행 홈, 미처리 예외·레이아웃 오류 미관찰. 여행/사진 영역의 새 편집 진입 버튼 확인. 실제 사진 선택·AI·직접 체크·새 기록은 누르지 않음. 화면 XML/사진/인증 로그는 저장·출력하지 않고 확인 boolean만 남김 |
| 실제 v8→v9 | 기존14테이블 전체 열/모든 값·DDL/인덱스·ID시퀀스 동일, 현재/기록 사진3파일 바이트 동일. 새9테이블만 추가/0건. 기기↔PC SHA-256·무결성/FK 정상. 아래 보존 범위 참조 |
| 실제 Gemini 요청 | 이번 구현 추가 호출0회. 실제3장 묶음 시간·품질은 측정하지 않음 |

## 저장과 호환 경계

새 current set이 없는 단계는 원래 stage_photos와 단일 분석을 그대로 읽는다. 명시적 편집 확정에서만 기존 사진을 기본 포함한 새 set으로 바꾸며, 멤버0인 current set은 옛 사진으로 되돌아가지 않는다. 같은 편집/적용 요청 재시도는 영수증을 반환해도 옛 set을 다시 현재로 만들거나 삭제 항목을 재생성하지 않는다. 변경 없는 확정 영수증은 비활성 metadata 행으로만 보관한다.

기록은 v8 또는 v9 중 한 첨부 family만 가진다. 기존 base snapshot_format1과 v8 format0/1 제약은 바꾸지 않는다. 새 기록의 사진 파일은 records namespace에서 장마다 독립 복사하며 원본/다른 기록과 공유하지 않는다. 한 기록의 사진별 근거를18행으로 제한하지 않는다.18은 한 SDK 응답의3장×6종 상한일 뿐이다.

새 기록의 raw JSON은 항목별 실제 분석ID/목적/종류/모든 고정 사진 슬롯에 연결해 최대3근거·8KiB로 검증한다. 원래 묶음/사용자 수정/직접 체크는 별개다. 파일 제외로 당시 원래 판정을 다시 계산하지 않는다. 파일/첨부 손상은 기록 본문·삭제를 막지 않으며 현재 자료에서 과거를 다시 생성하지 않는다.

파일 준비/게시 후 DB 원자 저장, DB 삭제 후 안전 정리를 지킨다. v8/v9 모든 UID 참조와 활성 복사 lease를 보호하고 조회 실패는 빈 집합으로 바꾸지 않는다. 실패 사진의 번호를 알리고 명시적 제외 시 다른 유효 복사본과 이전 제외 선택을 유지한다.

## 남은 확인

실제 Gemini 묶음 속도/정확도/출력 잘림·비용, 실물 휴대폰의 다중 선택/카메라·OS 강제 종료 복구/TalkBack,20MiB×3 최대 메모리 부하는 이번에 검증하지 않았다. 실제 모델 호출0회이며 모의 결과로 품질 합격을 선언하지 않는다. 조건부1건은 보존된v4사본 경로인 PHOTO_MIGRATION_SNAPSHOT을 지정하지 않아 건너뛴 기존 선택 시험이다. 실제 v8→v9 보존은 별도 직접 검증했다. 사용자 앱 제거·DB 초기화·개인 사진 커밋/외부 전송은 하지 않았다.

## 최종 검토와 실패 수정

독립 저장소 검토에서 호출자 목록 경합을 재현/수정했고, 기록 검토는 중대한 발견0건이었다. 전체 기능 검토의 P1사진 정리 경합과 P2계정 전환 복구 저널/수동 CRUD 후 후보 재검토를 각각 RED→GREEN으로 고쳤다. 관련 실패 보존 점검에서는 새 재분석이 실패/취소되면 이전 유효 후보를 계속 검토하고, pending은 차단하며 더 최신 성공/적용 뒤 옛 후보를 부활시키지 않도록3개 회귀를 추가했다. 원래 요청 검사는 응답 게시에서 유지하고 저장된 발견 적용은 최신 중복 동의를 별도로 확인한다. 마지막 수정 후 전체326개·정적 분석·Android3장 흐름과 일반 APK/기기 검증을 완료했다.

Android 확대 시험의 첫 실패는 이미지 로딩/스크롤 뒤 버튼이 화면 밖일 때 시험이 누른 경우였다. 기존 정상 시험과 같이 실제 표시/애니메이션 완료·hitTestable을 확인한 뒤 누르도록 시험 대기만 수정했다. 제품 동작이나 기대값을 완화하지 않았다.

## 실제 기기 보존 범위

기존 명시 승인에 따라 DB와 app_flutter/photos만 work/multi-photo-implementation/device-preservation/before·after1에 PC 로컬 보관했다. 인증 preferences/토큰·전체 AVD는 복사하지 않았다. 실제 원래 자료는 여행1/준비물4/단계 사진2/종류 연결4/비교 분석2+판정8/발견3+종류18/**기록1+물품4+AI4**와 현재2·기록1의 사진3파일이다. 일반 업데이트/재시작 후 해당14테이블 전체 값/모든 속성·두 체크/대상/전용·기록과 사진 해시가 같았다. 새 묶음 자료는 원래 앱에서 임의 생성하지 않아 새9테이블은0건이다.

새 형식 기록/다중 사진의 기능 검증은 별도 시험 DB·합성 사진·모의 AI로 수행했다. 원래 사용자의 사진을 분석·변경하거나 현재/기록 자료를 초기화하지 않았다. 보존 비교 원문은 comparison-after1.json, 실행 확인은 runtime-summary.json/detail-summary.json에 비밀 값 없는 요약으로 남겼다.

## 인계

공통 테마·pubspec·Firebase/Android 설정은 변경하지 않았다. features/bundles의 모델/저장/화면과 기존 PhotoCoordinator의 단일 선택기/정리 직렬화, PhotoFileStore의 공유 pin, AuthGate의 프레임 전 세대·기록의 첨부 family 분기를 보존한다. 원본/묶음/사용자 수정 판정과 직접 체크를 합치지 않는다. 새 소스는 커밋·푸시하지 않았다.

| 변경 영역 | 주요 파일 |
|---|---|
| 묶음 상태/저장/화면 | lib/features/bundles/bundle_models.dart·bundle_repository.dart·bundle_store.dart·bundle_coordinator.dart·bundle_widgets.dart |
| 입력/외부 분석 | photos/photo_gateway.dart·photo_coordinator.dart·photo_file_store.dart, analysis/firebase_analysis_gateway.dart·analysis_coordinator.dart |
| 인증/여행/복귀 연결 | app.dart, trips/trip_workspace.dart·return_review_models/store/dialog.dart·trip_repository.dart |
| 기록 보관/조회/삭제 | bundles/bundle_record_store.dart, records/record_evidence_*·inspection_record_store.dart·record_controller.dart·save_record_dialog.dart·record_pages.dart |
| 시험/문서 | test/bundle_*·기존 현재 버전 기대값, integration_test/multi_photo_bundle_test.dart·multi_photo_flow_test.dart 및 기존 회귀, PROJECT_CONTEXT/AGENTS/README·설계/계획/이 보고 |

작업 방식은 사용자가 지정한 기존 APP_PROJECT26·기능 브랜치를 유지했고 별도 checkout으로 Android Studio 경로를 바꾸지 않았다. 저장 계약 확정 후 UI/기록 파일을 분담했으며 같은 소스 파일은 동시에 수정하지 않았다. SDK 검증은 mutex로 직렬화했다. 사용자 검토 전 새 커밋/푸시는 하지 않았다.
