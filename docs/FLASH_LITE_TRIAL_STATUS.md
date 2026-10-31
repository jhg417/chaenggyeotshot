# Flash-Lite 시험용 연결·속도·인식 비교

2026-10-31 · 실제 SDK 비교 완료 / 이후 Flash-Lite·MINIMAL 기본값 사용자 확정

현재 상태: 비교 후 사용자 요청으로 Flash-Lite/MINIMAL을 기본값으로 전환했다. 시험 플래그와3.8 기본값 설명·명령은 아래 비교 당시의 이력이다. 최신 실행은 [Firebase 설정 안내](FIREBASE_AI_SETUP.md#flash-lite-기본-실행)를 따른다. 기본값 전환 검증은 문서 마지막 절에 기록한다.

## 변경과 경계

사용자가 `Flash-Lite + MINIMAL` 시험용 연결과 실제 속도/인식 비교를 승인했다. FR-013~018, BR-008·010·013~018·019~023, AC-012~019·020·026~028 및 OQ-01·07과 연결한다. 최종 지원 품목이나 운영 모델의 확정과 구분한다.

- `FIREBASE_AI_FLASH_LITE_TRIAL=true`인 빌드만 `gemini-3.5-flash-lite`/MINIMAL이다. 옵션이 없으면 기존 `gemini-3.8-flash`/LOW다. 두 설정은 같은 선택값에 묶여 있고 자동 fallback은 없다.
- `analysis_models.dart`의 모델명은 새 분석 요청 메타데이터에도 사용한다. 기존 행의 모델명·원래 판정·사용자 수정값을 덮어쓰지 않는다. UID/사진/분석 대응과 응답 저장 성공 후 반영 정책은 유지한다.
- 앱 대기 40초·사진 PNG 변환·프롬프트 `packing-presence-v1`·카탈로그 `trial-v1`·JSON 스키마·출력 상한4096을 유지한다. 첫 비교에서는 모델/추론 옵션만 바꿔 원인을 분리한다.
- UI·테마·인증·여행/준비물 CRUD·두 체크·필터/진행률·현재 사진·점검 기록·SQLite v6/저장 계층은 바꾸지 않는다. 새 패키지는 없다.

## 비교 방법

사용자가 제공한 기존 사진①~③과 `AI_PRETEST_RESULTS.md`의 시각적 대조를 사용한다. ①의 검은 기기는 보조배터리라는 사용자 실물 확인을 포함한다. AI Studio 응답을 정답으로 그대로 복제하지 않고 물품의 시각적 존재 여부만 기준으로 삼는다.

| 사진 | 확인됨 기준 | 확인되지 않음 기준 |
|---|---|---|
| ① | 칫솔·충전기·보조배터리 | 수건·물병·접이식 우산 |
| ② | 칫솔·물병·충전기·보조배터리 | 수건·접이식 우산 |
| ③ | 칫솔·물병·충전기 | 수건·접이식 우산·보조배터리 |

원래 사진을 앱 임시 캐시에 복사하고 기존 `PhotoFileStore` 검증·`StoredAnalysisImageSource` PNG 파생 경로를 그대로 호출한다. 원본 사진·인증 토큰·UID·프롬프트/응답 원문을 소스나 로그에 넣지 않는다. 비교에는 표준 종류6개만 전달하며 여행/물품 ID·이름·수량·메모·체크를 보내지 않는다. 모델에 보낸 PNG의 해시를 비교해 동일 입력인지 확인한다.

같은 기존 AVD `emulator-5554`에서 3.8/LOW 3회 후 3.5-Lite/MINIMAL 3회를 순차 실행하는 최대6회 계획이다. 각 사진/모델 조합은 한 번만 요청하며 자동 재시도하지 않는다. 별도 benchmark 진입점은 DB를 열지 않고, Firebase 공식 gateway의 입력·응답 검증을 거친다. 응답 전체를 관찰하는 진단 상한은120초이며 **사용자 앱의 40초를 늘린 것이 아니다**. 요청 시작 전 임시 캐시에 시작 표식을 남겨 재시작으로 같은 조합이 중복 실행되지 않게 한다. 이 실행 허용을 무제한 후속 호출의 승인으로 해석하지 않는다.

## 결과

실제 SDK 호출은 계획한6회로 끝냈다. 추가 자동 생성 호출은 하지 않았다. 두 모델의 사진①~③ PNG가 각각 동일함을 SHA-256/크기로 확인했다(1,615,317 / 1,719,971 / 1,743,536바이트). SDK 호출에는 기존 로그인과 App Check가 적용됐다. 아래 ‘전체’는 파일 검증·파생본 준비부터 엄격 응답 검증까지이며 여행 DB 저장 시간은 포함하지 않는다.

| 사진 | 3.8 Flash / LOW | 3.5 Flash-Lite / MINIMAL 준비 | Lite SDK 요청·응답 검증 | Lite 전체 | 기준 일치 |
|---|---|---:|---:|---:|---|
| ① | SDK120.023초에서 진단 시간 초과 |0.913초|10.196초|11.114초|6/6|
| ② | SDK120.003초에서 진단 시간 초과 |0.874초|9.706초|10.584초|6/6|
| ③ | SDK120.001초에서 진단 시간 초과 |0.967초|8.565초|9.536초|6/6|

- Lite는3/3 유효 응답, 전체 시간 중앙값10.584초·평균10.411초·범위9.536~11.114초다. 세 번 모두 앱40초 이내다. 이 수치는 세 장의 이번 실행 결과이며 지속적인10초 보장이 아니다.
- Lite의 종류별 존재 판정은18/18 기준 일치, 불확실0건이다. 수건·우산은 모두 확인되지 않음, 칫솔·충전기는 모두 확인됨, 물병은①미확인/②③확인, 보조배터리는①②확인/③미확인이다. 명확한 사진에서 불확실 응답이 없다는 사실을 불확실 처리 능력의 증거로 확대하지 않는다. 근거 문구의 정확성은 이번 자동 대조 점수에 포함하지 않았다.
- 3.8은3/3 진단 시간 초과여서 이번 Firebase SDK 실행의 인식 일치율을 계산할 수 없다. 성공하지 않은 응답을 물품 미확인이나 오인식0점으로 바꾸지 않는다. 진단 종료 뒤 SDK 고정 분류 로그에서503/unavailable도 관찰했다. 서버 상태 영향이 있어 모델 자체의 보편적 속도 차이나 정확한 속도 배수를 주장하지 않는다. 이전 AI Studio 사용자 보고의 정상18개 판정과 이번 SDK 비교는 실행 경로/설정이 달라 별도로 둔다.
- 시간 초과 뒤에도 공급자 처리가 계속될 수 있다. 관찰 종료·프로세스 종료를 과금 취소로 설명하지 않는다. 요청당 시작 표식과 PC 결과로 각 조합이 한 번만 실행됐음을 확인했다. 로그/보고에는 enum 판정·시간·입력 해시만 남기고 원래 응답 텍스트·키·토큰·UID를 남기지 않았다.
- **결론:** 현재 세 사진에서 Lite 시험 구성이 유효한 존재 판정을 앱40초 이내에 제공했다. 시험 연결을 유지할 근거는 있으나 최종 모델·후보6종 합격을 확정하지 않는다. 일반 앱을 Lite 옵션으로 실행해 사용자가 기존 사진 분석 흐름에서 시험할 수 있게 한다. 앱 UI/직접 체크/기록 저장은 그대로다.

## 검증·자료 보존

| 실제 수행 | 결과 |
|---|---|
| `./work/run_flutter.ps1 test --no-pub --dart-define=FIREBASE_AI_FLASH_LITE_TRIAL=true test/firebase_analysis_gateway_test.dart` 변경 전 | 새 시험에서 기대 Lite/실제3.8 불일치로 실패 확인 |
| 관련 SDK/모델/coordinator/저장소 시험, Lite 옵션 |24개 통과(추가 저장소 시험 작성 전 실행) |
| `./work/run_flutter.ps1 test --no-pub` |149개 통과·조건부1개 건너뜀 |
| `./work/run_flutter.ps1 test --no-pub --dart-define=FIREBASE_AI_FLASH_LITE_TRIAL=true` |149개 통과·조건부1개 건너뜀 |
| `./work/run_flutter.ps1 analyze --no-pub` |문제 없음 |
| 변경 Dart4파일 `dart format --output=none --set-exit-if-changed` |0개 변경 |
| `git diff --check` |통과(기존 일부 파일의 LF/CRLF 안내만 있음) |
| 일반 앱 `./work/run_flutter.ps1 run --device-id=emulator-5554 --target=lib/main.dart --no-pub --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=FIREBASE_AI_FLASH_LITE_TRIAL=true` |debug APK 빌드·자료 유지 설치·실행 성공. 기존 KGP 이행 안내가 있으나 빌드 성공 |
| 일반 앱 hot restart |1,195ms 성공. 임시 benchmark/이전 연결 진단 VM 확장 미포함, 나의 여행 화면·로그인 유지 확인. 관찰 로그의 미처리 예외/RenderFlex 오버플로 없음 |
| 실제 기기 DB/사진 보존 |시작 전 before·일반 앱 업데이트/hot restart 후 after1, SQLite v6 전체10테이블의 모든 열/값·DDL/인덱스·ID 순서 동일, 사진1장 바이트 동일. 기기↔PC SHA-256·integrity_check·foreign_key_check 정상 |

저장소 새 시험은 과거 분석의 모델명·원래 판정·수정값을 유지하면서 새 요청만 선택 모델명으로 기록하는 경계를 확인한다. 기존 기능 회귀에는 UI/로그인 세션 경계·여행/준비물·출발/복귀 독립 체크·진행률/필터·사진/기록 fixture가 포함된다. 조건부1개 건너뜀은 선택적인 과거 사용자 보존본 마이그레이션 시험이며 통과로 계산하지 않는다.

보존 경로는 사용자 명시 승인에 따른 Git 제외 `work/flash-lite-trial/device-preservation`이다. 실제 기기의 기록은0건이므로 비어 있지 않은 사용자 기록 보존은 이번 파일 대조가 아닌 기존 fixture 회귀 시험의 범위다. 시험 사진/모델 응답은 여행 DB에 저장하지 않았다. 앱 제거·데이터 초기화·실제 사용자 DB를 쓰는 통합 시험은 실행하지 않았다. 이번에는 Android 통합 시험을 추가하지 않았으며 추후에는 별도 DB와 `--no-uninstall`이 필수다.

최종 일반 APK에는 benchmark가 포함되지 않는다. 기기의 비교용 캐시 `cache/flash-lite-benchmark`만 해석 경로 확인 후 제거하고 일반 앱을 다시 실행했다. 앱 전용 사진 경로/원본은 건드리지 않았다. 고정 모델/옵션 선택2파일과 관련 시험2파일, 상태/실행 문서만 변경했다. 테마·trip_workspace·기존 사진/저장/인증 코드는 그대로이며 UI 디자인 채팅이 조정할 공유 화면 파일 변경은 없다. 기존 미커밋 변경을 보존하고 커밋/푸시하지 않았다.

## 표본 한계와 실행

세 장·각 조합1회로 평균 서비스 지연/P95·장기간 안정성·일반 정확도를 보장하지 않는다. 수건/접이식 우산은 존재 사진이 없고 칫솔/충전기는 부재 사진이 없다. 가림·흐림·어두운 환경·다양한 유사 물품의 불확실 처리와 실제 휴대전화는 별도다. 후보6종의 최종 지원4~6종 합격으로 확대하지 않는다.

Android Studio/CLI 실행·기존 모델 복귀 방법은 [Firebase 설정 안내](FIREBASE_AI_SETUP.md#flash-lite-기본-실행)를 따른다. 실사진은 Git에 추가하지 않고 비교용 진입점/자료는 `work/`에만 둔다. 최종 일반 앱은 `lib/main.dart`로 실행해 임시 benchmark 화면을 남기지 않는다.

근거: [Flash-Lite 모델](https://ai.google.dev/gemini-api/docs/models/gemini-3.5-flash-lite), [모델별 추론 옵션](https://firebase.google.com/docs/ai-logic/thinking). 3.8 Flash의 MINIMAL은 미지원이며400을 반환하므로 모델명만 바꾸거나 두 모델 모두 MINIMAL로 요청하지 않는다.


## 2026-10-31 기본 모델 전환

사용자가 비교 결과를 확인한 뒤 Flash-Lite/MINIMAL을 추가 모델 선택 옵션 없는 기본값으로 요청했다. `analysis_models.dart`의 `analysisModel`을 `gemini-3.5-flash-lite`로 고정하고 `firebase_analysis_gateway.dart`의 추론을 `ThinkingLevel.minimal`로 고정했다. `analysisFlashLiteTrial`/시험 환경 변수 분기를 제거했다. 기존 `FIREBASE_AI_FLASH_LITE_TRIAL=true/false`가 남아 있어도 모델을 바꾸지 않는다. 과거 결과의 모델명/원래 판정/수정값은 유지하고 새 분석만 Lite 모델명을 기록한다.

기존 Firebase 설정·ENABLE_FIREBASE_AI는 유지하므로 모델 선택용 옵션만 불필요해진다. 기본 AI 활성화 정책·40초·PNG/프롬프트/스키마/출력 상한·사용자 동의·독립 직접 체크/수정/복원·자동 저장·기록·SQLite v6는 그대로다. 이번 기본값 전환에서 추가 외부 모델 요청은0회이며 위9.536~11.114초는 이전 비교 결과다.

| 실제 수행 | 결과 |
|---|---|
| 기본값/과거 모델 보존 기대값으로 기존 관련 시험 수정 후, 구현 변경 전 실행 |2개가 기본3.8/기대 Lite 불일치로 실패해 원인 확인 |
| `./work/run_flutter.ps1 test --no-pub` |149개 통과·조건부1개 건너뜀 |
| `./work/run_flutter.ps1 test --no-pub --dart-define=FIREBASE_AI_FLASH_LITE_TRIAL=false test/firebase_analysis_gateway_test.dart test/analysis_repository_test.dart` |14개 통과. 옛 false 옵션도 기본 모델을 바꾸지 않음 |
| `./work/run_flutter.ps1 analyze --no-pub` |문제 없음 |
| 변경 Dart4파일 포맷 확인 |0개 추가 변경 |
| 일반 `lib/main.dart` 실행(기존 Firebase 설정/ENABLE_FIREBASE_AI만, 모델 선택 옵션 없음) |debug APK 빌드·데이터 유지 설치·실행 성공. 기존 KGP 이행 안내는 남음 |
| 실제 hot restart |1,252ms 및1,100ms 성공. 기존 로그인/나의 여행 화면 유지, 임시 시험/진단 VM 확장 없음, 관찰 로그에 미처리 예외/RenderFlex 오버플로 없음 |
| 실제 기기 before/after1 보존본 비교 |SQLite v6 전체10테이블 열/모든 값·스키마/인덱스·ID 순서 동일, 보관 사진1장 바이트 동일. 기기↔PC SHA-256·integrity_check·foreign_key_check 정상 |

보존 도구/원본은 명시 승인된 Git 제외 `work/flash-lite-default/device-preservation`에만 둔다. 현재 실제 기록0건의 한계는 이전과 같으며 비어 있지 않은 기록 보존은 fixture 회귀 시험으로 검증했다. 앱 제거·DB 초기화·실제 DB 통합 시험은 하지 않았다. Android 통합 시험을 새로 추가하지 않았다. 모델 품질/속도 재측정을 새로 했다고 보고하지 않는다.

변경 제품 파일은 위 모델/SDK 설정2개이며 관련 기존 시험2개와 요구사항·작업 지침·README·설정/상태/설계 문서를 정리했다. UI 테마·trip_workspace·사진/저장소/인증 코드·의존성은 그대로다. UI 디자인 채팅에 인계할 화면 수정은 없다. 기존 미커밋 변경은 보존하고 커밋/푸시하지 않았다.
