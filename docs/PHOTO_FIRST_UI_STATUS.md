# 사진 중심 UI/UX A 구현·PC 검증

2026-11-16 · 사용자 승인 [설계 v0.1 A](superpowers/specs/2026-11-15-photo-first-ux-design.md) · 기존 기준 PROJECT_CONTEXT1.47 / SQLite v12.

**완료: 코드 반영·PC 검증.** 최종 고유 회귀681개 확인·조건부1개 제외, 정적 분석 정상·변경 Dart19개 포맷 정상·합성21화면·PC hot reload·정상 APK 빌드 성공을 확인했다. 기기 설치·실물·실제 AI·사진 품질 시험은 하지 않았다. 전체 실행과 후속 화면 시험 재검증의 구분은 아래 표를 따른다.

## 변경사항 — 5줄

1. 홈에 사진 기반 준비물 관리 목적을 표시하고 복귀에도 사진 대조 바로가기를 추가했습니다.
2. 점검 행의 이름·수량·직접 체크를 우선하고 사진 상태와 별도 근거 버튼을 정리했습니다.
3. 사진 한 장의 중복 선택 띠를 없애고 사진 저장과 후속 전송 확인 문구를 구분했습니다.
4. 선택한 후보만 수량/별도 추가 동의를 노출하며 초안과 수량 확인은 재선택·확대 왕복에서 유지합니다.
5. 전송 필수 안내는 접힘 밖에 두고 확인된 대상은 요약하며, 키보드에서도 한 본문으로 작업합니다.

## 파일과 연결

- `lib/features/trips/trip_workspace.dart`: 홈 목적/단계별 사진 연결·짧은 보조 행동·사진 상태/근거와 물품 행 연결. 기존 저장·단계/UID·사진 흐름 콜백 유지.
- `lib/features/trips/checklist_widgets.dart`: 완료 요약·읽기 전용 사진 상태·독립 근거 버튼·동명/상태의 읽기 의미. 중요 별은 체크 영역 밖의 비조작 표시를 유지.
- `lib/features/bundles/bundle_widgets.dart`: 한 장의 선택 띠 생략·사진 저장/전송 확인·공통 검토 배치. 기존 전체 비율/확대·교체·순서·제거·파일 검증/디코딩은 그대로 사용.
- `lib/features/open_items/open_widgets.dart`: 선택 후보 표현·고정 후보 구별자·해당 분석 사진 진입·대조 대상 요약/같은 본문 펼침·필수 전송 안내. 사진 묶음/슬롯/사진 ID/소유/여행/단계/세대 확인 후 기존 확대를 호출.
- `lib/features/open_items/open_profile_editor.dart`, `lib/widgets/review_page_layout.dart`: 명시 저장·실패 입력/초점·키보드 전환 중 편집기/스크롤 수명 유지. 저장 성공 때만 초점 해제.

새 패키지·저장 기술·마이그레이션·인증/모델/프롬프트 변경은 없다. SQLite v12·두 체크·복귀 대상/전용·중요·원본/분석1024/디코딩2048/512/256·원래/수정 판정·불변 기록은 기존 계층을 그대로 사용한다. 시안의 합성 데이터/선택기/가짜 키보드/예시 이동은 제품 코드에 넣지 않았다.

## 독립 검토 보완

- 키보드 등장으로 정상 배치에서 낮은 배치로 바뀌어도 같은 편집기·스크롤을 유지하도록 고정 부모/키를 사용했다. 0→320→0 inset 전환과 저장 실패 중 전환을 재현해 보완했다.
- 직접 체크의 읽기 의미에 canonical 동명 구별자와 사진 상태를 포함했다. 미분석/대조 이름 미확인도 읽히며 근거 버튼의 조작은 체크와 분리했다.
- 실패 초점과 동명 후보 구별은 승인 설계의 요구이므로 검토의 경미 등급보다 우선해 보완했다. 고정 후보 번호는 원래 응답 순서이며 선택/필터로 바꾸지 않고 저장 이름에 합치지 않는다.
- 구형 읽기·기록/DB/인증 계층은 변경하지 않았다. 실물 TalkBack·실제 사용자 자료 대조·외부 AI 품질은 이번 PC 정적 검토에서 판단하지 않았다.

## PC 검증

작업 증거는 Git 제외 `work/photo-first-implementation-2026-11-16/`에 둔다. 아래 Flutter 명령은 저장소의 `./work/run_flutter.ps1` 실행기를 사용했다.

| 실제 명령/확인 | 실제 결과 |
|---|---|
| `test --no-pub --concurrency=1 --reporter=expanded` | 전체 실행은679통과·조건부1제외·변경 전 화면 전제의2개 실패(`full-final.log`). 숨기지 않고 해당 파일을 갱신/재시험했다. |
| `test test/open_workspace_test.dart --no-pub --concurrency=1 --reporter=expanded` | 위2개 모두 통과(`workspace-final.log`). 새 복귀 사진 진입→저장 후 전송 확인→일괄 체크, 근거 창의 판정 수정/복원, 중요 정렬 후 같은 ID의 근거 재진입을 확인. **최종 고유681개 통과 확인**이며 한 번의 전체 명령이681개 통과한 것으로 표시하지 않는다. |
| `test test/photo_first_transition_test.dart …` 및 후보 재현 시험 | 키보드 전환/실패 잠금·초점/사진 상태 의미4개 RED→GREEN(`review-red.log`/`transitions-green.log`). 동명 후보 번호도 RED 확인 후 전체 실행에서 통과. |
| Dart MCP `analyze_files`, `applyFixes=false` | 최종 **No errors**. 처음 나온 새 코드 정보7건은 해당 부분만 정리했다. |
| `dart format --output=none --set-exit-if-changed` + 변경19파일 | **19파일/0변경/종료0**. 무관한 전체 포맷 없음. |
| `test work/photo-first-implementation-2026-11-16/ui_render_test.dart --no-pub --concurrency=1 --reporter=expanded` | **1개 통과·합성21화면 PNG**, `render-final.log`. 320/360/412dp, 글자100/150/200%, 키보드 공간, 세로/가로·1/3장 사진·후보·전송 및 기존 기록/가져오기 배치를 확인. 초기 렌더 도구의 coordinator 재사용은 소유 수명에 맞게 분리했고 제품 코드를 우회하지 않았다. |
| `python work/photo-first-implementation-2026-11-16/host_reload.py` | 실제 `deviceId=flutter-tester` 확인·**hot_reload=true·실행 오류 이벤트0·종료0**(`host-result.json`). 합성 표현만 실행했으며 정상 앱 인증/AI/실제 DB 실행은 아님. |
| `build apk --debug --no-pub --target-platform=android-arm64,android-x64 --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false` | **일반 앱 debug APK 빌드 성공·종료0**, `build.log`. `build/app/outputs/flutter-apk/app-debug.apk`. AI 코드를 컴파일한 것이며 실제 요청 성공을 뜻하지 않고 설치하지 않았다. |

조건부1개는 보존된 외부 v4 파일 경로 `PHOTO_MIGRATION_SNAPSHOT` 미지정 시험이다. 이를 실행하려고 사용자 자료를 읽거나 복사하지 않았다. 기존 Firebase 플러그인의 향후 Built-in Kotlin 전환 경고는 남아 있으며 패키지/SDK 설정은 바꾸지 않았다.

합성 Flutter 화면: [홈](reviews/assets/2026-11-16-photo-first-implementation/home.png) · [점검 목록](reviews/assets/2026-11-16-photo-first-implementation/checklist.png) · [복귀](reviews/assets/2026-11-16-photo-first-implementation/return.png) · [사진 한 장](reviews/assets/2026-11-16-photo-first-implementation/photo-one.png) · [후보](reviews/assets/2026-11-16-photo-first-implementation/candidates.png). 가상 문구·합성 사진·시험 DB만 사용한 PC 렌더이며 실제 사용자 사진이나 인식 품질 증거가 아니다.

## 보존·제한

- 시작 파일의 SHA-256과 소스 사본을 기준으로 이번 변경만 대조한다. 광범위한 기존 미커밋 변경을 취소/재작성/커밋하지 않는다.
- 시작237파일 중 UI/시험 수정17개를 제외한 **220파일 원본 해시 일치**, 새 UI/시험2개(`source-comparison.json`). 저장소·모델·DB 구조/마이그레이션·인증·모델/프롬프트·Android/의존성/로컬 설정은 그대로다. 이 수치는 실제 사용자 DB/사진 바이트 대조가 아니다.
- 실제 기기의 DB·사진을 읽거나 복사하지 않으며 앱 설치/제거/초기화/자동 복원을 하지 않는다. 원본·ID/UID 보존 시험은 별도 합성 자료의 기존 회귀로 확인하는 범위다.
- 초기 SDK 캐시 접근은 샌드박스 밖 실행이 필요했다. 기존 SDK/저장소 검증 실행기를 사용하며 도구/설정은 변경하지 않았다.
- 첫 전체 실행은 바뀐 문구·낮은 화면의 단일 스크롤에 맞춰 과거 고정 헤더 전제 시험을 갱신하기 위해 중단했다. 중단 실행을 전체 통과로 세지 않는다. 합성 사진의 Windows 파일 잠금은 시험 전용 임시 폴더 정리에서만 짧게 재시도한다.
- 실물 휴대전화·실제 AI·사진 품질 시험은 계속 보류한다.

기능 개발 측 인계: 새 저장/coordinator API는 없다. 공통 검토 배치의 본문/스크롤 키와 부모 구조를 유지하고, 비선택 후보를 숨길 때 `_CandidateDraft`를 다시 만들지 않는다. 이름·수량·메모/두 체크·동명 순서·실제 전송 스냅샷은 기존 경계에서 처리한다. 미검증 항목은 실물/실제 IME·TalkBack·일반 AI 품질/속도/제공자 조건이다.
