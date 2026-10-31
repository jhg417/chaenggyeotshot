# AI 분석 요청·판정 표시·수정/복원 구현 현황

**최신 v0.3 구현:** 사용자 권장안/SQLite v7 승인을 반영해 빈 출발 사진 발견·후보 검토/원자적 추가·복귀 목록 대조를 구현했다. 기존 수동/대조 경로·두 체크·원래 판정/수정·사진/기록은 유지한다. 최신211개 host·Android8개·실제 v6→v7 자료 보존과 한계는 [출발 생성 보고](DEPARTURE_DISCOVERY_STATUS.md)를 따른다. 아래 본문은 v0.2 구현 이력이며 기존 실사진 비교를 새 자동 등록의 실제 인식 시험으로 확대하지 않는다.


2026-10-30 구현, 2026-10-31 실제 기기 자료 보존 추가 검증. 사용자 승인 설계 v0.2의 구현 보고다. 실제 Gemini 호출·인식 합격과 모의 외부 응답 시험을 구분한다. 세부 기능/운영 조건은 [승인 설계](superpowers/specs/2026-10-30-ai-analysis-design.md), 실제 연결 준비는 [Firebase 설정 안내](FIREBASE_AI_SETUP.md)를 따른다.

## 구현

- 공식 firebase_ai 5.1.0·firebase_app_check 0.5.1 추가. 기존 firebase_core/auth·로그인·기본 상태 관리/Navigator 유지. 같은 FirebaseApp/Auth를 이용하고 App Check는 debug/Play Integrity를 구분한다.
- `lib/features/analysis/`에 모델·엄격 응답 검사·저장 경계·이미지 파생본·Firebase gateway·UID별 coordinator·UI를 분리했다. 서버·Firestore·Cloud Storage·직접 Gemini 키/HTTP 경계는 추가하지 않았다.
- 준비물 메뉴의 ‘사진 분석 종류’에서 명시적 연결. 기존/새 준비물 기본 수동, 이름/수량/메모 편집이 종류/체크를 바꾸지 않는다. 같은 종류는 요청1개·개별 판정 수정/복원·독립 체크다.
- 현재 단계 확정 사진1장·중복 없는 종류1~6개를 전송한다. trial-v1 여섯 종류와 gemini-3.8-flash는 시험용 시작 구성이며 최종4~6종 품질 합격을 의미하지 않는다.
- 파생본은 비율 유지 PNG·긴 변2048/1536/1024px·4MiB 이하이며 원본과 확정 경로를 바꾸지 않는다. 최대20MiB·50MP/정지 형식·안전 경로 검증은 기존 사진 저장소를 사용한다.
- 첫 외부 전송 안내·취소, 분석 상태/저장 실패·불확실·미분석 구분, 판정 상세/시각/설정 모델·원래 AI 근거·사용자 수정·원래 값 복원 구현. 직접 체크와 다른 터치/semantics 영역이다.
- 긴 대기는 기존 mutating/photo busy에 넣지 않는다. 직접 체크·미완료 필터·수동 기록을 계속 허용한다. 재분석 중 이전 판정은 읽을 수 있고 수정/복원만 잠시 막는다.
- 같은 사진 재분석 실패/취소는 이전 성공/수정 보존. 새 사진 확정은 해당 단계 결과만 미적용. 종류 revision·사진/단계·최신 요청·UID 세대·화면 이탈을 검사해 늦은 결과/옛 수정창을 차단한다.
- 인증 이벤트 즉시 이전 coordinator를 무효화한다. A→B→A가 화면 갱신 전에 연속 도착해도 이전 요청/전송 동의/메모리 저장 재시도를 재사용하지 않는다. 카탈로그 버전이 달라진 판정은 숨기고 재분석 안내를 표시하며 원본 데이터는 자동 재작성하지 않는다.
- 성공 결과/수정/복원은 SQLite 성공 뒤 반영한다. 원래 값은 수정하지 않는다. 받은 결과 저장 실패는 메모리에서 SDK 재호출 없이 재저장한다. 응답 유실/시간 초과·재실행 중단 요청은 자동 재전송/결과 조회하지 않는다. 실패 코드만 민감 정보 없이 저장한다.
- 앱 대기40초·앱의 자동 생성 재호출0회. SDK 5.1.0의 비스트리밍 client.makeRequest는 post1회인 것을 로컬 소스로 확인했다. 토큰 취득/제공자 내부 처리·과금 취소·외부 정확히1회까지 보장하는 것은 아니다.

## SQLite·사진·기록 보존

SQLite v6는 기존 여섯 테이블/인덱스를 유지하고 `packing_item_ai_types`, `ai_analyses`, `ai_analysis_items`와 새 인덱스만 만든다. v1~v4는 기존 업그레이드를 먼저 적용한다. 원래/수정 판정은 별도 열이며 photoId/sourceItemId는 스냅샷 맥락이다. 새 사진 교체를 막는 사진 FK를 추가하지 않는다.

가상 v5 보존 fixture에는 두UID·여행·준비물·두 체크·제외/전용·사진 두 장·pending·기존 불변 기록을 포함했다. 전체 여섯 테이블 값·기존 DDL/인덱스/sequence 일치, 부분 DDL 실패 롤백, 재연결 복원, UID 접근 차단, 종류 ABA·카탈로그 불일치, 원자적 게시/재시도, 여행 삭제 후 기록 보존을 시험한다. 실제 사용자 DB 검증과 구분한다.

사진 보관·교체/취소·원본 경로·보호 파일 정리는 재작성하지 않았다. 출발/복귀 직접 체크·대상/전용 정책·단계별 집계도 유지한다. 수동 기록 snapshot_format=1은 그대로이며 사진/AI 판정/수정값을 포함하지 않는 안내를 유지한다. AI 포함 시점별 기록 확장은 후속 필수 범위다.

## 실행한 검증과 진행 상태

작업 전 소스/문서106개 보존본과 Git 변경 상태를 기록했다. 기존 미커밋 UI/사진/기능 변경을 보존하고 커밋/푸시하지 않았다. 로그는 Git 제외 work/ai-analysis에 둔다.

| 검증 | 실행·결과 |
|---|---|
| 기준 전체 시험 | `./work/run_flutter.ps1 test --no-pub`: 115개 통과·1개 조건부 건너뜀 |
| 새 모델/저장소 | 미구현 실패 확인 후12개 통과. 실제 SQLite fixture, 여섯 테이블/DDL·기록 보존/롤백 검증 |
| gateway/coordinator/image | 미구현 실패 후10개 통과. 실제 coordinator/이미지 처리·SDK 어댑터, 외부 경계만 가짜이며 실제 Gemini 호출0회 |
| 화면 | 최종6개 통과.320dp·글자2배·키보드·체크 독립·원래 값 복원·재분석 읽기/편집 분리·A→B→A 두 경우·카탈로그 안내 |
| 실패 사유 재실행 | 기대한 실패를 재현한 뒤 수정, coordinator/저장소18개 통과 |
| 전체 회귀 최종 | `./work/run_flutter.ps1 test --no-pub`: 145개 통과·1개 조건부 건너뜀. 선택적인 과거 사용자 v4 보존본 경로가 없는 시험1개이며 가상 v1~v5 마이그레이션 시험은 통과 |
| 정적 분석 | `./work/run_flutter.ps1 analyze --no-pub`: 문제 없음. 새 파일 중괄호 형식만 정리 |
| Android debug 빌드 | `./work/run_flutter.ps1 build apk --debug --no-pub --dart-define-from-file=firebase.local.json`: 성공. SDK/Kotlin 도구 경고는 빌드 실패가 아님 |
| Android 통합 | 새 시험 AVD emulator-5556·별도 DB/사진 폴더·`--no-uninstall`: AI1개·복귀2개·기록2개·사진1개, 총6개 통과. AI 시험은 최종 인증/카탈로그 수정 후에도 재통과. 실제 외부 AI 대신 가짜 gateway |
| 독립 코드 검토 | 중요 결함1개(한 프레임의 A→B→A)를 실패 시험2개로 재현 후 보완. 작은 카탈로그 안내 누락도 실패 시험 후 보완. 실제 커밋 뒤 성공 확인만 유실되는 경계를 추가 시험해 SDK1회·성공 기록1개 유지 확인 |
| 최종 일반 실행 | `./work/run_flutter.ps1 run --device-id=emulator-5556 --no-pub --dart-define-from-file=firebase.local.json`: 일반 debug 앱 빌드/설치/실행 성공. `R` hot restart 1,547ms 성공, 새 기기의 로그인 화면 실제 캡처 확인. 관찰한 실행 로그에 Flutter 예외/오버플로 없음. AI는 기본 off |

초기 Android 묶음 시험에서는 AI 시험의 스크롤 직후 탭이 실제 배치 완료 전에 실행되어1개 실패했다. 시험 코드에 스크롤/프레임 대기를 보완한 뒤 AI 시험이 통과했고 최종 코드로 다시 통과했다. 나머지 복귀2·기록2·사진1개는 묶음 시험에서 통과했다. 이를 실제 Gemini 호출/인식 시험으로 보고하지 않는다.

최종 작업 전후 SHA-256 대조에서 원래 소스/문서106개 중88개는 동일했다. 기존 테마·사진 계층·인증 gateway·TripController/TripDetailController·기존 모델·Android manifest는 그대로다. 변경18개에는 공통 문서/의존성/최소 화면 연결/저장소 확장/시험 버전 기대값과 Flutter가 자동 생성한 플러그인 등록 파일이 포함된다. 새 분석 코드/시험/안내 문서는 별도 추가다. `git diff --check` 통과. 실제 DB 보존의 증거는 위 가상/native fixture 시험이며 파일 해시와 혼동하지 않는다.

## 2026-10-31 사용자 승인 후 실제 기기 보존 검증

사용자가 ‘PC 로컬 보존본 생성 허용’으로 명시 승인했다. `emulator-5554`의 기존 `Pixel_9_Pro`·`com.example.chaenggyeotshot`을 대상으로 DB와 앱 전용 사진 경로만 PC의 Git 제외 `work/ai-analysis/device-preservation/2026-10-31/`에 보존했다. 인증 토큰/환경 설정을 추출하거나 개인정보·사진을 외부에 전송하지 않았다. 앱 코드·기능 정책은 이번 추가 검증에서 변경하지 않았다.

- 원본은 SQLite v5, 여행1개·준비물3개다. 사진0장·점검 기록0건·진행 중 사진 요청0건이다. DB/부수 저널·사진 경로의 기기↔PC SHA-256 일치, SQLite integrity_check 및 foreign_key_check 정상이다. 원본 아카이브는 `before/app-data.tar`, 파일별 해시/집계는 각 보존본의 manifest.json에 둔다. 민감한 원본 내용은 보고서에 복제하지 않는다.
- 시작 시 기존 AVD의 system_server/package 서비스가 응답하지 않았다. 앱 프로세스가 없음을 확인하고 보존본을 먼저 확보했다. 일반 Android 재부팅이 응답하지 않아 `adb -s emulator-5554 emu kill`로 정상 종료하고 기존 사용자 디스크에 `emulator.exe -avd Pixel_9_Pro -port 5554 -no-snapshot-load`로 재시작했다. 데이터 초기화 없이 복구됐으며, 재부팅 후 추가 보존본(after1)의 v5 전체 테이블/스키마/ID 순서도 원본과 동일했다. 이번 APK 설치 전부터 발생한 기기 문제다.
- `./work/run_flutter.ps1 build apk --debug --no-pub --dart-define-from-file=firebase.local.json` 성공. `adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk`로 일반 앱을 데이터 유지 업데이트하고 `am start -W -n com.example.chaenggyeotshot/.MainActivity` 실행 성공. 앱 제거·DB 초기화·실제 사용자 DB를 쓰는 통합 시험은 실행하지 않았다.
- 업데이트 후(after2)와 종료/재실행 후(after3) 각각 원본과 대조했다. v5→v6이며 새 AI3테이블/인덱스만 추가됐다. 기존 여섯 테이블 및 android_metadata의 전체 열·모든 값·ID/UID·출발/복귀 체크·대상/전용·기록/사진 참조, 기존 DDL/인덱스·sqlite_sequence가 일치했다. 각 사본의 기기↔PC 해시·DB 무결성도 정상이다. v6의 AI3테이블은 비어 있어 실제 AI 요청이 추가되지 않았음을 함께 확인했다.
- 기존 로그인 유지·‘나의 여행’ 화면·기존 여행 상세의 출발/사진 분석 UI를 고정 접근성 레이블로 확인했다. 관찰한 앱 프로세스 로그에 Flutter 미처리 예외/오버플로·Android FATAL EXCEPTION 표시는 없었다. 개인 이메일/여행명/준비물명·전체 UI XML은 출력하거나 별도 파일로 보관하지 않았다.
- **실제 자료 검증 한계:** 이 기기에 저장된 사진/기록이 없어 비어 있지 않은 실제 사진 바이트·기록 내용 보존은 이 추가 검증의 증거가 아니다. 해당 경계는 앞서 통과한 가상/native fixture 시험으로 구분한다. 실제 Gemini 호출·인식 품질·App Check/콘솔 강제 설정은 계속 미검증이다. 추가 코드 변경이 없어 전체 단위 시험/분석을 반복하지 않았으며 위 2026-10-30 결과를 새로 실행한 것으로 보고하지 않는다.

보존 도구와 상세 비교는 Git 제외 work 경로에만 둔다. 기존 앱을 재실행해 사용할 수 있도록 유지하며, 백업 원본·보고서·비밀 설정을 Git에 추가하거나 커밋/푸시하지 않는다.

## 운영 한계·이전 승인 경계

2026-10-30에는 emulator-5554의 DB/사진 PC 보존본 생성이 자동 승인 검토에서 명시적 승인 부족으로 거절되어 실행하지 않았으며 새 AVD5556의 fixture만 검증했다. 이 경계는 2026-10-31 사용자 명시 승인과 위 실제 기기 검증으로 해소했다. 앱 제거·DB 초기화는 두 작업 모두 실행하지 않았다.

MCP 저장소 전체 루트 등록도 자동 검토에서 광범위한 파일 접근을 이유로 거절되어 등록하지 않았다. 로컬 Flutter/Dart 명령으로 분석·빌드·시험을 진행한다.

기본 앱은 AI 설정 안내를 제공하며 실제 생성은 `ENABLE_FIREBASE_AI=true`로 명시적으로 켠다. 이는 초기 보안/이용 조건 설정 전의 자동 외부 요청을 막는 구현 설정이다. 외부 전송 전 Firebase AI Logic·로그인 사용자 강제·App Check·모니터링 본문 제외·모델 이용 자격/비용/한도를 확인해야 한다. 콘솔·결제·실제 사용자 사진 전송은 이번에 실행하지 않았다.

최종 지원 품목/정량 합격·실물 기기의 인식 속도/품질·Play Integrity 배포 확인·실사진 외부 성공/실패별 검증·TalkBack/외장 키보드·AI 포함 기록 확장은 미검증 또는 후속 범위다. 실제 앱 전체의 AC 통과로 확대하지 않는다.

## UI 채팅에 전달

기존 팔레트/테마는 그대로다. 새 분석 컨트롤은 사진 영역 아래, 판정 행은 기존 체크 타일 밖이다. `trip_workspace.dart`, `checklist_widgets.dart`, `analysis_widgets.dart`를 함께 확인한다. 별도 PageRoute로 이탈하면 분석 채택을 취소하지만 팝업/수동 기록 저장 창과 단계 전환은 체크/기존 기능을 막지 않는다. 이름·수량·메모·체크/필터를 분석 입력 식별값에 섞지 않는다.


## 2026-10-31 시간 초과 진단과 승인 합성 시험

- 사용자의 시간 초과/연결 오류를 조사했다. 전달된 에뮬레이터 시작 로그의 gRPC JWT는 Firebase 인증과 별개다. 조사 중 기존 AVD가 종료되어 기기 연결이 없었고, 원래 사용자 디스크에 -no-snapshot-load로 재시작해 부팅25.2초·인터넷 VALIDATED·기존 앱 유지를 확인했다. 앱 제거·데이터 초기화·그래픽/호스트 DNS 변경은 하지 않았다.
- 단계 로그를 적용한 사용자 재시험에서 사진 준비0.9초, App Check 제공자 활성화0.02초, SDK17.6초 후 연결 오류 분류를 관찰했다. 이후 사용자 재시도는 SDK 대기 중 앱40초에 끝났다. 앱 프로세스가 바뀐 요청도 있어 첫 연결 오류의 원래 SDK 예외 분류는 확정하지 못했다. 이17.6초 오류까지 아래 지연과 같은 원인으로 단정하지 않는다.
- 실제 사진 전송 없는 SDK 진단에서 App Check 토큰 발급0.5~1.6초, 로그인 토큰3~5ms, 같은 SDK의 고정 시험 문장 countTokens1.6초를 확인했다. 인증 없는 Firebase API 호스트 루트 GET도 HTTPS 응답을 받았다. 루트 GET의400은 실제 생성 요청의 오류 코드로 해석하지 않는다. 이 진단들은 토큰 값/UID/사진/사용자 입력을 출력하지 않았다. 잘못된 토큰·미인증 요청을 서버가 차단하는 음성 시험이나 콘솔 강제 설정 완료를 증명하지는 않는다.
- 사용자가 ‘합성 사진1회 시험 허용’으로 명시 승인했다. 같은 Firebase AI Logic SDK·설정 모델 gemini-3.8-flash·low thinking·출력 상한4096·구조화 응답으로 단색2×2 PNG/수건1종을 정확히1회 요청했다. 앱의40초와 별개로 진단만 최대120초 관찰하도록 준비했으며 **43,745ms에 엄격 응답 검증까지 정상 완료**했다. 사진/여행/체크/점검 기록에는 저장하지 않았다. Codex가 실행한 생성 요청은 이 합성1회이며 사용자의 수동 재시도와 구분한다. 허용 횟수는 사용 완료로, 추가 자동 생성 호출의 승인이 아니다.
- 정상 응답이 앱의40초 뒤에 올 수 있음을 확인했다. 단일 측정으로 평균/P95·실사진 정확도·모든 시간 초과 원인을 확정하지 않는다. 사용자는90초 대기 연장보다 실제 속도 개선을 원했다. 현재40초·3.8Flash/low·PNG 전송·기존 검증/저장 정책을 유지하며90초로 변경하지 않았다.
- 다음 속도 개선은 제안이다. [공식 thinking 표](https://firebase.google.com/docs/ai-logic/thinking)에 따르면3.8Flash는 MINIMAL 미지원이며 설정하면400이다. 현재 LOW를 더 낮추는 대신 [저지연3.5Flash-Lite](https://ai.google.dev/gemini-api/docs/models/gemini-3.5-flash-lite)의 MINIMAL과 짧은 결과를 같은 사진으로 비교하는 안을 검토한다. 모델/옵션 전환·추가 비교 호출·속도 목표는 아직 승인/실측되지 않았다. 상한만 낮춰 결과가 잘리는 방식으로 정상 판정을 만들지 않는다.
- 영구 변경은 analysis_coordinator.dart/firebase_analysis_gateway.dart의 debug 전용 고정 단계/시간·SDK 예외 종류/HTTP 코드/고정 키워드 분류 로그다. UID·키·토큰·사진/물품/프롬프트/응답/SDK 오류 원문을 기록하지 않는다. 임시 debug 연결/합성 생성 서비스와 bootstrap 연결은 진단 후 제품 코드에서 제거했다. 보존/SDK 진단 산출물은 Git 제외 work/ai-timeout-debug에만 둔다.
- 관련 SDK/coordinator11개와 전체147개(조건부1개 건너뜀) 통과, 정적 분석 문제 없음. 일반 debug APK 빌드/설치/실행, hot reload 및 임시 진단 제거 후 hot restart를 확인했다. 모델/사진/수량/체크·SQLite 구조·블루·화이트 UI는 변경하지 않았다. 기존 실제 자료 보존의 최종 비교는 아래 추가 확인에 기록한다.

### 임시 진단 제거 후 최종 확인

- 임시 연결/합성 생성 코드를 제거한 최종 소스로 `./work/run_flutter.ps1 test --no-pub`를 실행해 147개 통과·조건부 1개 건너뜀을 확인했다. 관련 11개 시험과 정적 분석도 통과했다. 변경한 Dart 2파일 포맷은 추가 변경 0개, `git diff --check` 통과다.
- `./work/run_flutter.ps1 build apk --debug --no-pub --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true` 성공. 기존 Kotlin 플러그인 이행 안내는 남아 있으나 빌드는 성공했다. 일반 APK를 `adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk`로 데이터 유지 업데이트하고 재실행했다. 최종 앱에는 임시 진단 서비스가 포함되지 않는다. 모델 추가 호출은 하지 않았다.
- 사용자 수동 재시도 후 확보한 after1과 최종 업데이트/재실행 후 after2를 대조했다. SQLite v6의 전체 10테이블 열/모든 값·DDL/인덱스·ID 순서와 보관 사진 1장의 바이트 해시가 동일했다. 기기↔PC SHA-256, integrity_check, foreign_key_check도 정상이다. 보존본은 명시 승인된 Git 제외 `work/ai-timeout-debug/device-preservation`에만 둔다. 기록은 현재 0건이므로 비어 있지 않은 실제 기록 보존을 이번 대조로 주장하지 않는다.
- 직전 사진 보완 완료 시점의 소스/시험/의존성 75파일 SHA-256과 비교해 이번 영구 제품 코드 변경은 분석 debug 로그 2파일뿐임을 확인했다. bootstrap·UI·테마·저장소·기존 사진 처리는 동일했다. 기존 미커밋 변경을 보존했고 커밋/푸시하지 않았다.


## 2026-10-31 Flash-Lite 시험 연결·실사진 비교

사용자가 Flash-Lite/MINIMAL 연결과 비교를 별도로 승인했다. 이전 합성1회 승인과 구분해 기존 사진3장×두 모델을 최대6회 계획으로 실행 완료했다. Lite는3/3 정상 응답·총9.536~11.114초·표본18/18 존재 판정 기준 일치다. 기준3.8은3회 모두120초 진단 시간 초과이며 늦은503도 관찰해 인식 비교 불가로 남긴다. 일반 정확도/평균 서비스 속도·최종 품목 합격으로 확대하지 않는다.

`FIREBASE_AI_FLASH_LITE_TRIAL=true`인 빌드만 Lite/MINIMAL이며 기본3.8/LOW·앱40초·기존 프롬프트/PNG·검증·저장·UI는 유지한다. 실제 호출·정확도 정의·실행 명령·기기 보존 비교는 [Flash-Lite 보고](FLASH_LITE_TRIAL_STATUS.md)를 따른다. 추가 모델 자동 fallback이나 무제한 비교 호출을 추가하지 않는다.


## 2026-10-31 Flash-Lite/MINIMAL 기본값 확정

사용자가 비교 후 추가 모델 선택 옵션 없는 기본값을 확정했다. 모델/추론을 Lite/MINIMAL로 고정하고 시험 분기를 제거했다. 기존 Firebase/AI 활성화 설정과40초·UI·데이터 정책은 유지한다. 과거 분석 모델/원래 판정/수정값은 그대로이고 새 요청만 Lite다. 추가 외부 모델 호출0회, 기본 전체149개·옛 false 옵션 관련14개 통과, 정적 분석·일반 Android 업데이트/hot restart·실제 SQLite10테이블/보관 사진 일치를 확인했다. 상세 명령과 한계는 [기본값 전환 보고](FLASH_LITE_TRIAL_STATUS.md#2026-10-31-기본-모델-전환)를 따른다.
