# Figma 후속 UI/UX 적용·PC 검증

2026-11-15. 기준: PROJECT_CONTEXT 1.47·AC-122~126, [승인 범위](superpowers/specs/2026-11-15-figma-ui-refinement-design.md), [실행 계획](superpowers/plans/2026-11-15-figma-ui-refinement.md), [Figma 검토 화면](https://www.figma.com/design/yDU16ZdwmM2eyYoajA9iz6?node-id=4-4248)과 [코드 근거](https://www.figma.com/design/yDU16ZdwmM2eyYoajA9iz6?node-id=9-424).

## 변경사항 — 5줄

1. 이메일은 계정 메뉴로 모으고 가져올 여행은 이름 중심으로 보여줍니다.
2. 중요 물품만 파란 별을 붙이고 지정·해제는 물품 메뉴에서 합니다.
3. 사진 편집·후보 검토 화면을 넓게 쓰며 확인·취소 버튼을 구분합니다.
4. 추가할 물품 선택과 수량 입력·확인을 서로 다른 구역에 둡니다.
5. 기록의 기술 문구를 덜고 모델·시각은 ‘분석 정보’에서 봅니다.

## 현재 상태

5가지 UI 개선·독립 검토 보완과 PC 검증을 완료했다. 전체670개 회귀·정적 분석·변경17개 포맷·합성19화면·PC hot reload·정상 APK 빌드가 통과했다. 실물·실제 AI·사진 품질 시험은 보류 상태다. 아래는 이전 수행과 최종 결과를 구분한다.

## 변경 파일과 보존 경계

| 파일 | 이번 변경 |
|---|---|
| `lib/features/trips/trip_workspace.dart` | 계정 메뉴·짧은 기록 진입. 기존 로그아웃·UID/저장 잠금 유지 |
| `lib/features/trips/trip_import_picker.dart`·`trip_create_dialog.dart` | 고유 원본 이름은 번호 생략, 동명/미확인은 번호 유지. 실제 ID/선택/생성 경로 유지 |
| `lib/features/trips/checklist_widgets.dart` | 중요 항목의 읽기 전용 별·기존 메뉴에서 지정/해제·저장/오류/재시도 유지 |
| `lib/features/bundles/bundle_widgets.dart` | 기존 사진 초안/확정/취소를 유지하는 전면 편집 표현 |
| `lib/features/open_items/open_widgets.dart` | 후보 전면 검토·선택/수량 확인 구분·짧은 대조 제목. 기존 입력/근거/동의 경로 유지 |
| `lib/features/records/record_evidence_widgets.dart` | 내부 형식 문자열 제외·선택적 모델/시각. 원래/수정/당시 상태/근거/오류 유지 |
| 관련 위젯 시험·PROJECT_CONTEXT·AGENTS·이번 설계/계획/보고 | 실제 동선·작은 화면·저장/계정 전환 회귀와 승인/검증 상태 기록 |

Figma의 가상 여행/사진·선택기·설명 토글·Noto 글꼴은 이식하지 않았다. 기존 파랑 `#345FC6`·흰색 표면·Material3·시스템 글꼴·기본48dp와 스캐닝/오류 안내를 유지한다. 중요 메뉴는 기존 원하는 bool 콜백만 호출하며 저장 성공 전 별/정렬을 변경하지 않는다. 원본 사진/분석1024px/미리보기2048px·SQLite v12/schema3/기록format0~3·불변 기록/독립 사본·StorageHealth·인증/저장/UID 세대는 변경 대상이 아니다.

## 실제 PC 검증

로그·작업 시작 사본·합성 자료는 Git 제외 `work/figma-ui-implementation-2026-11-15/`에 있다. 모든 Flutter 시험은 기존 `work/multi-photo-implementation/run_flutter_locked.ps1`을 통해 직렬 실행했다. SDK/캐시 접근만 허용받아 기존 Flutter3.47.5/Dart3.13.4를 사용했고 SDK·프로젝트 설정을 수정하지 않았다.

| 검증 | 실제 결과 / 로그 |
|---|---|
| 계정/원본/기록 RED | 제품 수정 전 1개 통과·예상한 새 UI 실패9개, 컴파일 오류 없음. `home-info-red.log` |
| 계정/원본/기록 관련 GREEN | 최종48개 통과. `task1-green-final.log`. 첫 GREEN의 시험 선택자/동명 원본 기대 오류는 시험을 바로잡고 재실행 |
| 중요 메뉴 RED | 제품 수정 전1개 통과·예상 실패12개. `task2-red.log` |
| 중요 메뉴·근접 회귀 GREEN | 13개+28개 통과. `task2-green.log`·`task2-regression.log` |
| 사진/후보 전면 검토 | 제품 수정 전 예상 RED3개·통과10개(`task3-red-confirmed.log`), 최종7파일39개 통과(`task3-green-final.log`). 새 입력 시험의 화면 밖 tap/키보드 자동 노출 기대를 바로잡고 재실행 |
| 첫 전체 회귀 | 662개 통과·1개 실패·외부 v4 보존본 조건부1개 제외. 실패는 `record_evidence_ui_test`의 기존 모델 표시 기대이며 새 ‘분석 정보’ 펼침 동선으로 수정. `full-suite.log` |
| 독립 검토 보완 | 계정 전환/저장 중 메뉴·미확인 원본 식별·전송 단계·하드웨어 스크롤의 새7개 RED→GREEN 통과. `final-fixes-red.log`·`final-fixes-green-final.log`. 수정 후 최종 전체 회귀도 통과 |
| 최종 전체 회귀 | **670개 통과·조건부1개 제외·실패0**, exit0, 5분28초. `full-suite-final.log`. 조건부 제외는 외부 v4 보존본 경로 미제공 시험이며 실물/현재 자료 시험으로 대체 보고하지 않음 |
| 정적 분석·최종 포맷 | `analyze --no-pub` 문제0/exit0(18.3초), 변경 Dart17개 `format --output=none --set-exit-if-changed` 0변경/exit0. `analyze-final.log`·`format-check-final.log` |
| 합성 Flutter 화면 렌더 | 1개 시험 통과·화면 PNG19장. 홈/계정/중요 메뉴·사진/세로/후보·작은 화면/200%/키보드·전송/가져오기·기록/분석 정보, 레이아웃 예외0. `render-final.log` |
| PC hot reload | 실제 `app.start.deviceId=flutter-tester` 확인·`hot_reload=true`·실행 오류 이벤트0·exit0. `host-result.json`·`host-run.log`. 정상 앱/기기 실행과 구분한 합성 표현 진입점 |
| 정상 `lib/main.dart` Android debug APK 빌드 | AI 활성/실제 Firebase 클라이언트 설정의 arm64+x64 debug APK 빌드 성공/exit0, Gradle16.0초. `build-final-corrected.log`. 설치/실행 없음. 최초 명령은 PowerShell 쉼표 인자 해석으로 CLI exit64였고 옵션을 하나의 문자열로 인용해 바로잡음 |
| 보호 파일/설정·비밀 패턴/문서 링크 | 시작 사본348개(제품/문서332개·Git 제외 Gradle 캐시16개)에서 제품 보호110개·로컬 설정1개 원본 동일. 캐시6개는 빌드로 갱신됐고 `git check-ignore -z --stdin`으로 제외 규칙을 확인. 허용 UI7개 외 lib 변경0·비밀 패턴0·깨진 상대 링크0. `preservation-final.json` |

관련 시험은 비로그인/UID 교체·지연 저장/실패/결과 미확인·원본 실제 ID/선택 필드/새 체크·기록 고정 상태·작은 화면/큰 글자를 검사하며 실제 인증/AI 품질을 대신하지 않는다. 최종 실행 명령은 다음과 같다. 아래 경로는 저장소 루트 기준이며 설정 값/토큰은 출력하지 않았다.

```powershell
& .\work\multi-photo-implementation\run_flutter_locked.ps1 test --no-pub --concurrency=1 --reporter=expanded
& .\work\multi-photo-implementation\run_flutter_locked.ps1 analyze --no-pub
$taskDartPaths = Get-Content work/figma-ui-implementation-2026-11-15/format-paths-final.json -Raw | ConvertFrom-Json
dart format --output=none --set-exit-if-changed @taskDartPaths
& .\work\multi-photo-implementation\run_flutter_locked.ps1 test work/figma-ui-implementation-2026-11-15/ui_render_test.dart --no-pub --concurrency=1 --reporter=expanded
python work/figma-ui-implementation-2026-11-15/host_reload.py
& .\work\multi-photo-implementation\run_flutter_locked.ps1 build apk --debug --no-pub '--target-platform=android-arm64,android-x64' --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false
python work/figma-ui-implementation-2026-11-15/verify_preservation.py
```

렌더는 실제 제품 위젯·메모리 DB·합성 사각형 PNG·사용 불가/fake gateway를 사용했다. 검증 PNG의 한국어 표시는 PC의 맑은 고딕을 시험에서만 로드하며 제품 시스템 글꼴은 바꾸지 않았다. 작은 화면/큰 글자/키보드에서는 제목·하단·본문의 스크롤과 필수 입력 바로가기로 접근함을 시험했고, 실제 렌더 파일도 확인했다. `photos-412.png`·`candidates-412.png`·`home-412.png`·`candidates-keyboard-320-200.png`·`photos-320-200.png`·`record-ai-412.png`가 포함된다.

APK는 `build/app/outputs/flutter-apk/app-debug.apk`에 생성했다. Firebase 플러그인의 기존 KGP 적용 방식에 대한 향후 Flutter 호환 경고가 남지만 이번 빌드는 성공했다. 경고를 이유로 SDK/플러그인/프로젝트 설정을 변경하지 않았다. 이 빌드는 실제 인증·AI 연결 성공이나 기기 배치를 검증한 결과가 아니다.

한 번의 독립 읽기 전용 코드 검토에서 Critical0·Important3·Minor1을 찾았다. 열린 계정 메뉴의 세션/저장 상태 재검사, 전송창의 현재 단계, 후보 화면의 단일 주 스크롤을 보완했다. 원본 재조회 실패의 캐시 번호는 저장 값에 영향을 주지 않지만 승인 AC-122의 선택 식별을 완성하기 위해 같은 수정 범위에 포함했다. 수정 전7개 실패→수정 후7개 통과와 최종 전체670개 통과를 확인했다. 플랫폼 격리/명시 대조 이름 시험 자료를 바로잡았으며, 올바른 자료에서도 단계 문구만 제거하면2개 실패하는 것을 재확인 후 복구했다. 보류한 코드 발견은 없고 추가 broad 리뷰는 수행하지 않았다.

## 자료 보존과 미검증

작업 시작 사본348개에는 제품 소스/문서/리소스332개와 기존 Git 제외 Gradle 캐시16개가 포함됐고, 로컬 클라이언트 설정은 해시만 만들었다. 기존 미커밋 작업을 포함한 이 사본과 비교하며 Git HEAD 전체 diff를 이번 변경으로 보고하지 않는다. 저장/인증/모델/코디네이터·Android 소스/자산/설정110개는 보호 파일로 별도 비교했다. 정상 APK 빌드가 캐시6개를 갱신한 것은 제품 변경과 구분했고 캐시를 과거 사본으로 되돌리지 않았다. 사용자 DB·원본/기록 사진을 열거나 복사·삭제·정리하지 않았으며 실제 기기 자료의 바이트 대조는 수행하지 않았다. 별도 시험 DB/합성 사진의 회귀와 보호 소스 비교를 실제 기기 자료 검사로 확대해 설명하지 않는다.

기기 설치·실물 휴대전화/TalkBack·실제 Firebase 인증/메일·실제 AI 호출·사진 품질 시험은 보류했다. DB 초기화·앱 제거·자동 복원·패키지/설정 변경·커밋/푸시는 하지 않는다.

## 작업 판단

기존 승인된 SQLite v12/UI 미커밋 상태가 있는 명시 프로젝트에서 파일 소유권·시작 사본을 기준으로 작업한다. 별도 HEAD 작업 복사본은 이 최신 상태를 포함하지 않으므로 만들지 않았다. 중요 위젯과 사진 검토 보조 작업은 한 번에 한 명씩 수행하고 Flutter 실행 슬롯을 공유해 SDK 경합을 피한다. 최종 검토는 별도 읽기 전용 reviewer가 이번 작업 사본과 비교한 diff만 확인한다.
