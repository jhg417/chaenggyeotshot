# 전체 UI/UX A·R1~R5 구현·PC 검증

기준일: 2026-11-15. 사용자 승인 [상세 설계 v0.1](superpowers/specs/2026-11-15-ui-ux-system-design.md)·[계획](superpowers/plans/2026-11-15-ui-ux-system.md)·PROJECT_CONTEXT 1.45 / AC-117~121에 따른다.

## 변경사항 — 5줄

1. 같은 이름의 복귀 물품을 메모·고정 번호·수량으로 구별한다.
2. 긴 선택 목록에서도 현재 단계·선택 수·확정 행동을 찾게 한다.
3. 사진은 한 장씩 크게 보고 관리 메뉴와 저장 행동을 정돈한다.
4. 근거 사진의 확대 버튼과 검토 입력·확인 상태의 왕복 보존을 제공한다.
5. 기록의 당시 사진·AI 상세와 오류·사진 제외 행동에 쉽게 접근한다.

## 구현 범위

기본은 단순하게 보이고 자세한 내용은 필요할 때 펼치는 A를 적용한다. 기존 파랑·시스템 글꼴을 유지하고 대화상자 표면만 공통 흰색으로 명시했다. 색상 설정 외의 전면 테마/패키지·새 내비게이션 구조를 도입하지 않는다.

여행/준비물 저장, 체크·중요 표시, 사진/기록의 게시·정리와 SQLite v12/31앱테이블·인증 방식·AI 모델/프롬프트/40초·분석1024px는 변경하지 않는다. 앱의 실제 AI 분석 요청·기기 설치·실물·사진 품질 시험은 이번에 실행하지 않는다.

| 구분 | 표현·연결 변경 | 유지한 경계 |
|---|---|---|
| R1 | 복귀 대상의 메모/고정 번호·의미 레이블 | canonical 순서/실제 ID·단건 저장 성공 후 반영·제외/재포함 시 체크/별 보존 |
| R2 | 앱바 단계 맥락, 가져오기/대조 목록과 요약·확정 분리 | 원본 선택 스냅샷/원자 생성·영수증·20개는 AI만의 한도·조회 실패/0개 구분 |
| R3 | 대표 사진/번호·관리 접힘·본문 촬영/선택·저장만/저장후분석·작은 화면 전면 표현 | 원본 비율/순서·초안/취소·빈 묶음 명시 확인·저장 성공 후 별도 전송 확인 |
| R4 | 동일 요청의 근거 사진 연결·축소/맞춤/확대 | 파일 검증/재읽기/디코딩2048·512·256·원래/수정 판정/직접 체크 분리·검토 초안 |
| R5 | 당시 첨부 바로가기·실패 상태 노출·기록 저장의 오류/명시 제외 접근 | 불변 당시 목록/판정·독립 사본·format0~3·여행/기록 삭제 정책·현재 상태 |

현재 유효 판정 수와 전체 직접 체크 대상 수를 구분해 표시한다. 현재 overview에는 가장 최근 한 요청의 전체 전송 수가 직접 제공되지 않고 선택 밖의 이전 유효 판정도 보존하므로, 이를 ‘이번 전송 수’라고 꾸미지 않는다. 사진 결과가 많아져도 자동 완료·수량 합산·중요도 지정은 하지 않는다.

## 변경 파일

제품 Dart 13개와 시험 Dart 10개를 작업 시작 사본과 비교했다. Git의 기존 미커밋 변경 전체를 이번 변경으로 계산하지 않는다.

| 영역 | 파일 |
|---|---|
| 공통 표면·현재 단계 | `lib/theme/app_theme.dart`, `lib/features/trips/trip_workspace.dart` |
| 동명 식별·복귀 선택 | `lib/features/trips/item_review_labels.dart`, `return_targets_dialog.dart`, `return_review_dialog.dart` |
| 여행 생성·가져오기 | `lib/features/trips/trip_create_dialog.dart`, `trip_import_picker.dart` |
| 사진 편집·확대 | `lib/features/bundles/bundle_widgets.dart`, 새 `lib/features/photos/photo_zoom_viewer.dart` |
| 후보·대조·근거 | `lib/features/open_items/open_widgets.dart` |
| 당시 첨부·기록 저장 | `lib/features/records/record_pages.dart`, `record_evidence_widgets.dart`, `save_record_dialog.dart` |

새 시험은 `ui_ux_selection_test.dart`, `ui_ux_photo_controls_test.dart`, `ui_ux_record_access_test.dart`, `ui_ux_review_edge_test.dart`다. 기존 `open_analysis_flow_test.dart` 등 6개 시험도 동선과 경계에 맞춰 보완했다. 제품 요구사항은 PROJECT_CONTEXT 1.45·AC-117~121, 작업 기준은 AGENTS.md에 반영했고 설계의 과거 제안 상태·변경 이력은 보존했다.

## PC 검증 기록

로그·작업 전 사본·해시는 Git 제외 `work/ui-ux-system-implementation-2026-11-15/`에 있다. Flutter 명령은 기존 `work/multi-photo-implementation/run_flutter_locked.ps1`을 사용했다. SDK·패키지 원본은 수정하지 않았다.

- 전체: `test --no-pub --concurrency=1 --reporter=expanded` → **650개 통과·조건부 1개 제외·종료 0**, `tests-serial-final.log`. 제외는 기존 외부 v4 보존본이 있어야 하는 시험이며 이번 UI 시험을 제외한 것이 아니다.
- 관련: 사진 15개·기록 40개·선택 35개·리뷰 보완 113개, 마지막 하단 보완 20개가 각 해당 실행에서 통과했다. 전체 수에 다시 더하지 않는다.
- 정적 분석: `analyze --no-pub` → **문제 0**, `analyze-final.log`.
- 변경 Dart: `dart format --output=none --set-exit-if-changed <23개 변경 파일>` → **23개·수정 필요 0**, `format-final.log`.
- 실제 Flutter 합성 렌더: `test work/ui-ux-system-implementation-2026-11-15/ui_render_test.dart --no-pub --reporter=expanded` → **1개 통과·13화면 PNG**, `render-final.log`. 320/360/412dp·글자 100/150/200%·키보드·세로/가로 사진·후보·기록을 확인했다.
- PC 실행: `python work/ui-ux-system-implementation-2026-11-15/host_reload.py` → 실제 `deviceId=flutter-tester` 확인 후 **hot reload 성공·실행 오류 이벤트 0·종료 0**, `host-result.json`. `--show-test-device run --no-pub --machine --device-id=flutter-tester`로 합성 UI 진입점만 실행했다. 정상 앱의 로그인/AI 연결을 실행한 시험으로 확대하지 않는다.
- 정상 앱 빌드: `build apk --debug --no-pub --target-platform=android-arm64,android-x64 --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false` → **APK 빌드 성공·종료 0**, `build-final.log`. 산출물은 `build/app/outputs/flutter-apk/app-debug.apk`이며 설치하지 않았다. 기존 Firebase 플러그인의 향후 Kotlin 전환 경고는 남았고 SDK/패키지는 변경하지 않았다. AI 활성 플래그로 컴파일한 것이며 실제 인증·분석 성공을 확인한 것은 아니다.

처음 전체 시험은 637개가 통과했다. 리뷰 보완 후의 기본 동시 실행에서는 648개 통과·2개 실패·1개 제외였고, 두 실패는 짧은 고정 대기로 SQLite 작업 완료를 기다리는 시험이었다. 분리 실행 14개 및 최종 직렬 전체 실행은 통과했다. 이를 이유로 제품 저장 속도·정책·DB를 바꾸거나 실패 시험을 제외하지 않았다. 기본 동시 실행에서의 시험 대기 안정성은 아직 보완 여지가 있다.

### 독립 리뷰와 작은 화면

독립 리뷰에서 찾은 동명 레이블 충돌·대조 대상 구별·구형 판정 집계·썸네일/확대 읽기 오류 분리·필수 동의 접근·접힘 밖 중복 동의·분석 당시 사진 맥락 7건을 재현 시험 후 보완했다. 추가로 320dp·글자 200%·키보드 300dp에서 하단이 넘치는 문제를 재현하고 안내와 버튼 전체를 스크롤하게 했다. 마지막 읽기 전용 재검토에서 잔여 Critical/Important/Minor는 0건이었다.

넓이가 작고 키보드가 큰 경우에는 제목/선택 요약·입력 목록·하단 안내/행동을 각각 스크롤할 수 있다. 모든 내용을 한 화면에 동시에 고정해 보인다는 뜻은 아니다. 전송 취소까지 모의 SDK 요청 0회와 필수 안내·입력·취소/동의 버튼의 접근을 시험했다. 손가락 조작·TalkBack의 실물 검증을 대신하지 않는다.

### 합성 화면 예시

아래는 제품 Flutter 위젯을 PC에서 렌더한 화면이며 실제 사용자 사진·계정·AI 응답을 포함하지 않는다.

| 화면 | PNG |
|---|---|
| 사진 편집·세로 원본 비율 | [412dp](reviews/assets/2026-11-15-ui-ux-system/photos-portrait-412.png) |
| 동명 복귀 대상 | [360dp·글자 150%](reviews/assets/2026-11-15-ui-ux-system/targets-360-150.png) |
| 긴 가져오기 목록 | [320dp·글자 200%](reviews/assets/2026-11-15-ui-ux-system/import-320-200.png) |
| 당시 기록·첨부 바로가기 | [412dp](reviews/assets/2026-11-15-ui-ux-system/record-412.png) |

## 자료 보존과 미검증

검증은 별도 PC 시험 DB·합성 사진·모의/비활성 분석 gateway를 사용했다. 실제 사용자 DB/원본/기록 사진을 읽거나 복사·정리하지 않았다. 기기에서 v12 자료를 대조한 실측으로 확대하지 않는다. 기존 미커밋 작업은 시작 사본과 비교했으며 커밋·푸시는 수행하지 않았다.

작업 전 321개 파일 사본/해시를 기준으로 Android·앱 진입점·인증·저장·컨트롤러·모델·gateway·의존성 등 보호 대상 **94개 원본이 동일**함을 확인했다. 스키마/마이그레이션·ID/UID·독립 체크·중요 값·사진 참조·불변 기록을 처리하는 저장 코드는 이번에 수정하지 않았다. 기존 마이그레이션/재개방/저장 실패·계정 전환·기록 보존 시험은 전체 회귀에 포함됐다. 실제 기기 자료의 전후 해시 검사는 하지 않았다.

로컬 클라이언트 설정 `firebase.local.json`도 빌드 전후 해시가 동일하다. 설정 본문이나 비밀 값은 보고서·커밋에 포함하지 않았다.

새/변경 Dart·Markdown에서 개인 키·Google API 키·GitHub 토큰·JWT 패턴은 발견되지 않았다. 이 제한된 패턴 검사가 모든 종류의 비밀 정보 부재를 보장하지는 않는다. 작업용 로그/사본은 `work/` 밖으로 배포하거나 커밋하지 않았다.

실물 TalkBack·손가락 조작·시스템 카메라/picker/권한·실제 원격 AI·사진 품질/속도는 계속 미검증·보류다. 차후 기기 시험도 보존 절차·별도 시험 DB·동일 서명·제거 없는 업데이트·`--no-uninstall`을 따른다.

## 기능 개발 측 인계

새 저장 인터페이스·모델/프롬프트·제품 정책 결정은 없다. 확대는 호출부의 파일 검증/재읽기/UID 세대를 유지하는 표현 위젯이다. 근거 사진에서 돌아와도 수량 확인·별도 추가 동의·복귀 초안은 명시 저장 전까지 같은 검토에 남는다. 기록 파일을 복구한 뒤에는 사용자가 실패한 읽기를 다시 시도해야 하며 작은 썸네일의 캐시 성공으로 확대 오류를 지우지 않는다. 실제 기기 앱은 이번 작업으로 업데이트하지 않았다.

## 2026-11-15 후속 — 과거 제한·상태 문구 정리

PROJECT_CONTEXT 1.46·FR-014/BR-014·018/AC-096~098에 따른 작은 문구 수정이다. 앞선 A/R1~R5의 전체 시험·APK 빌드 수치와 아래 후속 검증을 구분한다.

변경사항:

1. 화면에 남아 있던 ‘후보6종’·‘이전6종 기준’·시험용 후보 안내를 일반 준비물 안내로 정리했다.
2. 과거 결과의 ‘이전 참고’는 ‘지난 분석’으로, 맥락 불일치는 ‘사진 · 재분석 필요’로 구별했다.
3. 기록의 불일치 안내는 현재 여행이 아닌 저장 당시 사진·대조 정보를 가리키게 했다.

제품 변경은 `analysis/analysis_widgets.dart`, `analysis/discovery_widgets.dart`, `open_items/open_widgets.dart`, `trips/return_review_dialog.dart`, `records/record_evidence_widgets.dart`, `records/record_pages.dart`의 문구와 해당 줄의 포맷뿐이다. 저장소/판정 유효성 검사/복귀 체크/인증·모델/프롬프트/사진·기록 형식은 바꾸지 않았다. 과거 parser·enum·판정 원본·수정값의 호환 읽기는 유지하며, 과거 결과를 현재 자유 품목 분석 결과로 바꾸지 않는다.

PC 검증:

- 기존 runner의 `test test/departure_discovery_ui_test.dart test/open_record_ui_test.dart test/return_review_ui_test.dart test/ui_ux_review_edge_test.dart test/open_workspace_test.dart test/open_widgets_test.dart test/record_evidence_ui_test.dart test/record_ui_test.dart --no-pub --concurrency=1 --reporter=expanded` → **74개 통과·종료0**. 기존 시험의 문구 기대값 4개 파일만 갱신했으며 별도 문구 전용 시험은 추가하지 않았다.
- `analyze --no-pub` → **문제0·종료0**. 변경 Dart10개 `format --output=none --set-exit-if-changed` → **수정 필요0**.
- 합성 기록 위젯만 실행하는 PC `--device-id=flutter-tester`의 실제 deviceId를 확인하고 **hot reload 성공·실행 오류 이벤트0·종료0**. 정상 앱의 인증/AI 실행으로 확대하지 않는다.
- `lib/`의 ‘6종’·‘이전 참고’ 문자열은 **0건**이다. 작업 전 332개 파일 사본과 비교해 변경 범위를 확인했으며 보호 대상94개 원본은 동일하다. 실제 사용자 DB·사진 파일에는 접근하지 않았다.

후속 로그/사본은 Git 제외 `work/analysis-label-cleanup-2026-11-15/`에 있다. 전체 시험·APK 빌드·기기 설치는 이번 문구 수정에서 반복하지 않았다. 실물 점검·실제 AI 호출·사진 품질 시험 보류와 기존 미커밋 변경을 유지하며 커밋/푸시는 하지 않았다.
