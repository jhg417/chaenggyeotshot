# UI/UX 정돈·파란 스캔 적용 및 검증

2026-11-05 · PROJECT_CONTEXT 1.36 / AC-091~095 · 기준 커밋 515a4b1

사용자가 승인한 [페르소나 검토 R-01~05](reviews/2026-11-05-ui-ux-persona-review.md)를 현재 Flutter 프로젝트에 적용했다. 검토 보고서는 당시 제안 이력으로 남기고, 실제 구현·검증 상태는 이 문서로 구분한다. 새 패키지·SQLite 마이그레이션·인증/AI 서비스 변경은 없다.

## 변경사항 (5줄 이내)

1. 준비물의 사진 상태를 짧게 표시하고 필요한 곳에 `이름 확인`을 붙였다.
2. 큰 사진 미리보기·최대 3장 번호 선택·사진 정보 펼침·사진별 관리 메뉴로 정돈했다.
3. 후보 근거는 펼쳐 보고, 이름은 선택창에서 직접 확인·저장하며 필수 수량 확인은 유지했다.
4. 실제 AI 응답을 기다릴 때만 파란 스캔을 표시하고 준비·저장·실패·취소를 구분했다.
5. 기록의 직접 완료 요약을 먼저 보이고 사진 탭 확대·큰 글자·움직임 감소 표현을 맞췄다.

## 제안 (5줄 이내)

1. 다음 기기 확인에서는 사진 선택·관리·확대와 큰 글자/TalkBack을 먼저 확인한다.
2. 검증용 APK는 AI 비활성이라 실제 분석과 스캔을 시작하지 않는다.
3. 실제 사진 품질·속도 시험과 외부 AI 호출은 계속 보류한다.
4. 폰 업데이트는 기존 보존 절차와 직접 `adb install -r` 경로를 별도로 확인한 뒤 진행한다.
5. 이번 작업은 커밋·푸시하지 않았다.

## 화면과 연결

| 개선 | 적용 내용·주요 파일 | 유지한 경계 |
|---|---|---|
| R-01 항목 상태 | `open_widgets.dart`: 이름 확인 필요/분석 전과 행동을 가까이 표시 | 미분석·미확인·불확실·이전 결과·실패를 합치지 않음. 직접 체크와 별개 |
| R-02 사진 | `bundle_widgets.dart`: 대표 사진 전체 비율, 번호 선택, 정보 펼침, 사진별 순서/교체/제거 메뉴, 넓은 확대 보기. `trip_workspace.dart`: 구형 사진도 묶음 관리가 있으면 한 진입 사용 | 대표 사진 선택은 DB 순서나 원본을 바꾸지 않음. 촬영/선택·선행 안내·편집 취소/명시적 확정·누락 재시도 유지 |
| R-03 후보/이름 | `open_widgets.dart`, 새 `open_profile_editor.dart`: 후보 근거 접힘, 대조 이름 인라인 확인/수정, 미적용 후보 수 표시 | 이름 자동 확정 없음. 필수 수량 확인·중복 동의·전송 확인·실패 입력 유지. 조회 실패/pending을 0개로 확정하지 않음 |
| R-04 작업 표시 | 새 `analysis_activity.dart`, `analysis_activity_widgets.dart`와 두 coordinator: 준비/응답 대기/저장 메모리 상태, 사진 안의 약 2초 파란 선/띠, 취소 후 안내 | 여행/단계/사진 ID가 맞는 대기에만 스캔. 가짜 퍼센트·ETA·검출 위치·사진별 완료 없음. 로컬 저장 재시도는 AI 재호출 안 함 |
| R-05 기록/접근성 | `record_pages.dart`, `record_evidence_widgets.dart`: 직접 완료 요약→기록 당시 사진/판정, 사진 탭 확대, 당시 사진 정보 펼침 | 불변 기록만 조회. 제외/누락 안내 유지. 스캔은 터치/음성 탐색을 가로채지 않고 움직임 감소에서는 정적 테두리 |

`AnalysisActivity`는 UI 조회 정보이며 저장 권한·직접 체크·성공 처리를 결정하지 않는다. 원래 AI 판정/사용자 수정/직접 체크의 값은 계속 분리한다. 취소·계정 변경·늦은 결과의 기존 세대 경계를 유지한다. **기존 코드는 단계 탭 전환에서도 대기 요청을 취소한다. 이번에는 이 동작을 유지했으며 새 비취소 정책을 도입하지 않았다.**

### 코드 검토 후 보완

- 기존 후보가 있는 재분석 중 목록을 새로 읽어도 pending을 0후보로 캐시하지 않는다. 취소 완료 후 해당 단계의 후보 상태를 다시 읽는다.
- 요청 오류/시간 초과/응답 검증 실패에서는 로컬 실패 기록을 기다리기 전에 스캔부터 멈춘다.
- 수정 이름을 접으면 실제 확인할 이름을 보여줘 숨은 초안으로 저장되지 않게 한다.

하위 에이전트가 읽기 전용 검토로 찾은 위 3건은 실패 시험을 먼저 확인한 뒤 보완했다. 재검토에서 해당 지적의 새 결함은 발견되지 않았다. 독립 검토를 실제 사용자 조사나 실물 시험으로 표시하지 않는다.

## 실제 검증

아래 명령의 runner는 `./work/multi-photo-implementation/run_flutter_locked.ps1`다. `work/`는 Git 제외 임시 도구·로그이며 제품 실행에 새로 필요한 의존성을 두지 않았다.

| 실행 | 결과 |
|---|---|
| `test --no-pub --concurrency=1 --reporter=expanded` | **502개 통과 / 조건부 1개 제외**. 외부 v4 보존본 경로 미지정에 따른 기존 조건부 제외. 최종 로그 `work/ux-refinement-2026-11-05/full-tests-final.log` |
| `test --no-pub --concurrency=1 --reporter=expanded test/open_coordinator_test.dart test/open_profile_editor_test.dart test/photo_ui_test.dart` | 취소/지연 실패 정리/이름 초안/구형 사진 경로 **11개 통과** |
| 사진·스캔·이름·묶음/자유 화면·기록 화면 8개 시험 파일 최종 실행 | **24개 통과**. `related-final.log`에 전체 파일/시나리오 기록. 전체 시험과 중복되므로 합산하지 않음 |
| `test --no-pub --concurrency=1 --reporter=expanded work/ux-refinement-2026-11-05/preview_test.dart` | 합성 도형 사진 3장/별도 임시 DB/시각 상태 주입 **1개 통과**. 갤러리·스캔·움직임 감소 PNG를 열어 배치 확인 |
| Dart `format --output=none --set-exit-if-changed` 변경 Dart 20개 | **0개 변경 / 통과** |
| `analyze --no-pub` | **No issues found**. 최초 지적 4개를 수정한 최종 결과 |
| `build apk --debug --no-pub --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=false --dart-define=USE_AUTH_EMULATOR=false` | **성공**, `assembleDebug` 33.4초. 설치/앱 실행은 하지 않음 |
| `apksigner verify --print-certs`, `aapt dump badging`, `git diff --check` | 서명/패키지·공백 검사 통과 |

최종 화면 시험은 작은 세로/가로 화면·큰 글자·키보드, 원본 비율/선택 순서 보존, 후보 상세와 수량 확인, 인라인 저장 실패/세션 변경, 직접 체크 분리, 기록 조회/사진 누락 안내, 스캔 터치 통과·움직임 감소·정지를 포함한다. 초기 전체 시험에서 구형 사진 경로 시험이 현재 묶음 진입을 찾는 문제를 발견해, 구형 기능만 제공하는 저장소 래퍼로 해당 호환 화면을 계속 검증하도록 보완했다. 중단된 초기 실행은 통과로 세지 않았다.

전체 시험 뒤의 보조 문구/최신 TickerMode API·분기 중괄호 정돈은 관련 24개와 최종 정적 분석/빌드로 다시 확인했다. 합성 화면 캡처는 호스트 맑은 고딕을 이용한 시각 시험용이며 제품의 시스템 글꼴 설정은 변경하지 않았다. 캡처용 상태 주입은 외부 모델 요청이나 인식 정확도 시험이 아니다.

### 확인용 산출물

- `work/ux-refinement-2026-11-05/gallery.png`: 실제 Flutter 사진 영역, 합성 도형 사진.
- `work/ux-refinement-2026-11-05/scanning.png`: 대기 시각 상태 주입, 스캔의 한 프레임.
- `work/ux-refinement-2026-11-05/reduced-motion.png`: 움직임 감소의 정적 표시.
- `work/ux-refinement-2026-11-05/chaenggyeotshot-ui-no-ai-debug.apk`: **AI 비활성 검증용**, 205,259,583 bytes.
- APK SHA-256: `c85db71e772dea972a8057bc97ec95032534bd6564d90261325c2c6384536aa7`.
- 패키지 `com.example.chaenggyeotshot`, minSdk 24 / targetSdk 36, 기존 debug 서명 SHA-256 `2dad6383d0d1f2a65f83f702ce02df3750f67fcbc2432739a2187ac1259e52e6` 유지.

빌드에는 기존 플러그인의 KGP/Built-in Kotlin 전환 예정 안내와 Android 도구 SDK XML 버전 경고가 나왔다. 이번 빌드는 성공했으며 UI 작업을 위해 패키지·Gradle·SDK 설정을 변경하지 않았다.

## 데이터·작업 보존 확인

- 작업 전 소스/설정 해시 443개를 기록했다. 변경된 파일은 이 보고서의 UI/coordinator/관련 시험/문서 범위이며 파일 누락은 없다. `pubspec.yaml`/잠금 파일·인증·SQLite 스키마/마이그레이션·저장소/모델·사진 파일 저장·기록 저장·AI gateway/모델/해상도·Android 및 로컬 Firebase 설정은 변경하지 않았다.
- 최종 보존 검사에서 핵심 보호 파일 58개의 해시가 모두 동일했고, 변경/신규 소스·시험·문서의 알려진 API 키/개인 키/토큰 패턴 검출은 0개였다. 검사 요약은 `work/ux-refinement-2026-11-05/preservation-final.json`에 남겼다.
- **사용자의 기기 DB·원본 사진·기록 파일은 이 작업에서 열거나 쓰지 않았다.** 별도 임시 DB와 합성 사진으로 독립 체크/사진 순서/기록·UID 경계를 시험했다. 이번 작업의 실제 기기 DB 전후 해시 비교라고 표현하지 않는다.
- DB 초기화·앱 제거·자동 복원·기기 업데이트·실제 AI/메일 호출은 0회다. 사진 품질 시험은 계속 보류한다.
- 기존 `.agents/` 미추적 자료와 앞선 페르소나 검토 보고서는 보존했다. 커밋·푸시는 하지 않았다.
- Android 통합 시험은 이번에 실행하지 않았다. 기존 integration 시험의 사진 메뉴 대기 selector만 새 키로 정리했으며 이를 기기 통과 결과로 세지 않는다. 추후 시행 때 별도 DB/합성 자료·보존 절차·`--no-uninstall`을 지킨다.

## 미검증·인계

실물 Android의 실제 배치/시스템 글꼴/TalkBack·앱 전환/백그라운드 동작, 사용자 기기의 직접 업데이트는 미검증이다. Android Studio가 이 폴더를 열고 있어도 기존 설치 앱이 자동 업데이트되었다고 보지 않는다. 코드는 현재 프로젝트에 반영되어 있고 검증용 APK만 새로 만들었다.

기능 개발에서는 새 메모리 진행 상태를 DB 필드나 체크 값으로 합치지 말고, 후보 수의 미확인/실제 0 구분과 실패 즉시 스캔 정지를 유지한다. 디자인 후속 작업은 공통 테마·`trip_workspace.dart`·`bundle_widgets.dart`·`open_widgets.dart`·기록 표현 파일의 동시 편집을 조정한다. 실제 AI 호출/사진 품질 시험 재개는 별도 요청을 기다린다.

## 후속 사용자 승인: 에뮬레이터 UI 실행 (2026-11-05)

- 사용자 요청으로 `emulator-5554` / `Pixel_9_Pro` / Android 사용자 0의 기존 앱에 위 AI 비활성 APK를 직접 `adb install -r --user 0`으로 업데이트했다. 설치는 `Success`이며 제거/초기화/자동 재설치는 하지 않았다. 설치 관리자의 서명 호환 검사에 통과했다.
- 앞서 허용한 로컬 보존 절차로 Git 제외 `work/ux-refinement-2026-11-05/emulator-launch-2026-11-05/device-preservation/`에 DB/저널·앱 전용 사진을 보관했다. 기기/PC 해시 일치와 DB 무결성을 확인했다. 설치 직후 `after1`, 콜드 부팅 후 `after2` 모두 기존 SQLite v10의 **31개 테이블 전체 값·구조/인덱스·시퀀스와 사진 5개 바이트가 동일**했다. 자동 복원은 하지 않았다.
- 기존 APK 전체를 별도로 읽어 서명을 확인하는 시도는 전송 지연으로 시간 초과했고 앱을 변경하지 않았다. 이후 서명 불일치 시 실패하고 제거하지 않는 직접 설치 경로를 사용했다.
- 초기에는 Android **시스템 UI** 응답 없음 창이 앱을 가렸다. 당시 시스템 UI ANR 이벤트 3건, 챙겼샷 ANR/크래시 이벤트는 각각 0건이었다. 정상 재부팅 뒤에도 부팅 중 시스템 UI가 멈춰, 동일 AVD를 정상 종료하고 `-no-snapshot-load -no-snapshot-save -gpu software`로 기동했다. AVD 데이터 삭제나 영구 설정 파일 변경은 없으며 소프트웨어 콜드 부팅 완료를 확인했다.
- `am start --user 0 -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n com.example.chaenggyeotshot/.MainActivity`로 실행하고 기존 로그인 유지·여행 상세의 새 항목 상태/이름 확인·큰 사진/3장 선택/사진 관리 UI를 실제 화면에서 확인했다. 기존 여행의 **출발 사진 영역을 열어둔 상태**다. 준비물/체크/사진/기록은 편집하지 않았다.
- 최종 앱 실행 로그의 Flutter/Fatal 오류는 0건이다. `ENABLE_FIREBASE_AI=false` APK라 실제 AI 호출·사진 품질 시험·스캔 실행은 하지 않았다. 실물 폰 시험은 여전히 미실행이며, 앞 절의 ‘기기 미실행’은 최초 구현 검증 시점의 이력으로 구분한다. 제품 코드·패키지/설정은 이번 후속 실행에서 수정하지 않았다.

## 후속 사용자 승인: AI 활성 에뮬레이터 실행 (2026-11-06)

- 사용자가 AI 활성 앱 실행을 요청하고 실제 분석은 직접 버튼으로 수행하기로 했다. 기존 소스/설정은 그대로 두고 `--target-platform android-x64 --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false --dart-define-from-file=firebase.local.json`을 사용한 일반 debug APK를 빌드했다. 빌드 성공(43.5초), 기존 debug 서명 검증에 통과했다. 이번 APK는 x86_64 에뮬레이터용이며 실물 폰 배포본으로 간주하지 않는다.
- 새 보존본은 Git 제외 `work/ai-enabled-launch-2026-11-06/device-preservation/`에 만들었다. 실제 기기/PC 해시와 DB 무결성이 일치했고 `adb -s emulator-5554 install -r --user 0` 후 SQLite v10 **31개 테이블의 전체 값·구조/인덱스·시퀀스와 사진 5개 바이트가 동일**했다. 앱 제거·초기화·자동 복원은 하지 않았다.
- 기존 로그인·여행과 사진 화면을 실행했다. 분석 버튼과 외부 전송 확인은 누르지 않았다. 시작 시 PID 로그의 Flutter/Fatal 오류 0건, `sdk_generate_begin` 0건이다. 게이트웨이는 사용자 요청 때 App Check/모델 생성을 진행하므로 실제 Firebase AI 요청 성공·품질·속도를 시험한 결과는 아니다.
- 소스/설정 273개 해시가 전후 동일하다. 기존 미커밋 변경·블루/화이트 UI·저장 정책·모델/해상도는 유지했다. 호스트 회귀 시험은 소스 변경이 없어 반복하지 않았으며 빌드/서명·기기 실행·보존 비교로 검증했다. 실물 폰은 조작하지 않았다.
- APK: `work/ai-enabled-launch-2026-11-06/chaenggyeotshot-ai-enabled-emulator-debug.apk`, SHA-256 `e829497c220b07b57264b79eb1efc843aa8fc981e3fa629bcd4f686b591a5345`. 실행·보존 요약은 같은 폴더의 `startup-summary.json`, `device-preservation/comparison-after1.json`, `source-comparison.json`에 기록했다. 이번 작업에서 실제 사진 분석/품질 시험은 수행하지 않았다.

## 사용자 후속 요청: 부드러운 하늘색 스캔·단계 표시 (2026-11-06)

- 기존 2초 단방향 반복의 끝→처음 순간 이동을 없애고, 밝은 하늘색 `#7DCEF4` 선/옅은 띠가 편도 2.6초 `easeInOutSine`으로 부드럽게 왕복하도록 했다. 스캔 중 사진 위에는 흰색 28% 불투명도의 장식 막을 표시한다. 원본 파일·전체 비율·확대/터치는 바꾸지 않으며 움직임 감소에서는 흰 막과 정적 테두리만 표시한다.
- 기존 실제 `AnalysisStep`을 **사진 준비 → AI 분석 → 결과 저장**으로 보여주고 각 단계의 완료/진행 중/대기를 구분한다. 현재 호출 구조에는 실제 완료율 콜백이 없으므로 퍼센트·남은 시간·단계별 임의 가중치를 만들지 않았다. 사진 안의 선 위치/왕복 횟수도 분석 완료율을 뜻하지 않는다. 요청 대기에서만 스캔하고 저장/취소/오류/세션 변경 경계를 유지한다.
- 제품 변경은 `lib/features/analysis/analysis_activity_widgets.dart`, 관련 시험은 `test/analysis_activity_widgets_test.dart`다. 순간 이동/단계 표시 부재의 실패 2건을 확인한 뒤 관련 **18개 통과**, 합성 사진/모의 시각 상태 렌더 **1개 통과**, 정적 분석 정상·변경 Dart 2개 포맷·일반 debug APK 빌드(10.9초)/서명 검증을 수행했다. 320px/2배 글자·단계 의미·사진 터치·모션 감소·즉시 정지·기존 출발/복귀 흐름을 포함한다. 이번 변경 범위에 맞춰 전체 호스트 시험을 반복하지 않았다.
- AI 활성 에뮬레이터용 APK를 직접 `adb install -r --user 0`으로 업데이트했다. `work/scan-softening-2026-11-06/device-preservation/`의 실제 전후 비교에서 SQLite v10의 **31개 테이블 전체 값·구조/인덱스·시퀀스와 사진 5개 바이트가 동일**했다. 사용자 분석 결과도 기존 행과 함께 보존했다. 앱 제거/초기화/자동 복원은 없고 인증·DB/사진 저장·AI gateway·모델/해상도·설정은 변경하지 않았다.
- 실행 오류 0건·시작 시 `sdk_generate_begin` 0건이다. 실제 분석 버튼은 누르지 않았으며 합성 화면 캡처를 실제 AI 품질/속도 시험으로 보지 않는다. 모의 화면은 `work/scan-softening-2026-11-06/scanning.png`, 움직임 감소는 같은 폴더 `reduced-motion.png`다. 빌드·검증·보존 로그와 APK도 같은 Git 제외 폴더에 두었으며 사진 품질 시험은 계속 보류한다.

## 후속 시간 초과 조사 (2026-11-08, 해결 확인 전)

- 사용자 요청의 기존 로그에서 App Check **활성화** 약304ms, SDK 호출 구간 **61,180ms**를 확인했다. 앱의 승인 대기 상한은 40초다. SDK 종료 로그는 `finally`에서 나오므로 정상 응답인지 예외 종료인지 기존 기록만으로 구분하지 못한다. SDK 호출 구간에는 토큰 취득·전송·모델 응답이 함께 포함되므로 이를 순수 모델 추론 시간이나 인증 성공의 근거로 쓰지 않는다. 조사에서 관찰한 고정 오류 문구는 없었고 Android의 검증된 인터넷 네트워크가 있었다.
- `firebase_analysis_gateway.dart`의 debug 진단만 보강했다. SDK 수신/종료 유형·허용 목록 오류 분류·토큰 수·완료 사유·앱 파싱 통과/거절을 기록하며 사진/응답 본문·UID·비밀번호/키/토큰 값은 기록하지 않는다. 모델·MINIMAL·1536px·출력 상한·40초·재호출/저장·늦은 결과 차단 정책은 유지했다. 이 변경을 속도 개선이나 시간 초과 해결 완료로 표시하지 않는다.
- 실제 AI 없이 기존 모의 gateway/코디네이터 시험 **16개 통과**, 정적 분석 정상, 변경 Dart 포맷·일반 debug APK 최종 빌드(10.0초)/서명 검증에 통과했다. 실제 외부 SDK 호출을 모의 시험으로 대체했다고 주장하지 않으며 단순 로그 변경에 별도 서비스/mock 서버·인증 설정을 도입하지 않았다.
- 진단 APK를 동일 에뮬레이터/사용자0에 직접 `adb install -r --user 0`으로 업데이트했다. `work/timeout-diagnosis-2026-11-08/device-preservation/`의 실제 전후 비교에서 DB v10의 **31개 테이블 전체 값·구조/인덱스·시퀀스와 사진 5개 바이트가 동일**했다. 앱 시작 시 짧은 프로세스 조회 공백 뒤 정상 실행·로그인 유지·사진 영역을 확인했다. Flutter/Fatal 오류 0건, 시작 시 실제 생성 요청 0건이다. 앱 제거·초기화·자동 복원은 하지 않았다.
- 사용자가 직접 한 번 재분석한 뒤 늦게 끝난 SDK 메타데이터를 확인하도록 요청했다. 조사 중 에이전트의 실제 AI 호출은 0회이며, 추가 결과 수신 전에는 원인 세분화/지연 감소를 확인하지 못한 상태다. 원래 관측은 `work/timeout-diagnosis-2026-11-08/original-observation.json`, 후속 허용 필드 로그는 같은 폴더 `read_diagnostics.py`/`diagnostic-events.json`에 구분한다. 과거6종 속도 수치를 현재 자유 품목 합격/성능 보장으로 쓰지 않는다.

공식 [Firebase 지연 문제 안내](https://firebase.google.com/docs/ai-logic/faq-and-troubleshooting)는 thinking 설정을 우선 확인하도록 안내하며 현재 앱은 이미 MINIMAL이다. 조사 시 [Google Cloud 공개 상태](https://status.cloud.google.com/)에는 광범위 중대 장애가 표시되지 않았지만 개별 요청의 지연·네트워크·프로젝트 문제를 배제하는 근거는 아니다.

### 사용자 후속 실행·승인된 인증 시간 측정 결과 (2026-11-08)

- 사용자가 직접 한 요청은 SDK 시작 후 **약54.4초**에 응답을 받았다. `finish=stop`, 차단 없음, 입력3,645/출력1,015토큰이며 `open_validation passed`로 앱 응답 형식 검사도 통과했다. thinking 토큰 수는 미제공(-1)이므로 0이라고 단정하지 않는다. 현재 40초 제한이 먼저 만료돼 이 늦은 응답은 정상 저장/적용 경로로 들어가지 않았다. 파싱 통과를 실제 물품 인식 정확도 합격으로 쓰지 않는다.
- 인증 시간 진단의 첫 자동 승인 검토는 VM에서 세션 자격증명에 접근할 위험을 이유로 차단했다. 이후 사용자가 **VM 디버그 기능에서 App Check·Auth 토큰의 취득/갱신 시간을 측정**하도록 명시적으로 허용했다. 토큰 값은 PC로 꺼내거나 로그/파일에 남기지 않고 성공 여부와 시간만 반환하도록 실행했다. 사진·DB·AI 생성 API는 진단에서 사용하지 않았다.
- 실행 앱에 표현식 컴파일 서비스가 없어 최초 평가는 실행되지 않았다. 재설치/초기화 없이 `flutter attach`로 기존 앱의 디버거만 연결한 뒤 단일 행 표현식을 평가했다. 측정 완료 후 `d`로 디버거만 분리했고 앱은 계속 실행 중이다. 진단용 로컬 포트도 닫았다.
- 측정값: App Check 캐시51ms / Auth 캐시27ms / App Check 강제 갱신2,179ms / Auth 강제 갱신2,288ms, 모두 취득 가능 상태였다. 이는 별도 시점의 측정이며 원래 요청 당시 인증 시간을 직접 측정한 값은 아니다. 현재 관측에서는 인증이 수십 초 지연되는 현상이 재현되지 않아, AI 요청 전송/처리/수신 구간을 다음 성능 조사 대상으로 본다.
- 보관 자료는 `work/timeout-diagnosis-2026-11-08/credential-probe-result.json`, `credential-probe-audit.json`, `diagnostic-events.json`이다. 새 AI 생성 시작은 추가되지 않았고 에이전트의 실제 AI 생성 호출은 0회다. 이번 측정 중 제품 코드·모델·40초 정책·DB/사진/체크/기록을 수정하지 않았으며 **실제 속도 개선·시간 초과 해결 완료는 아직 아니다.**
