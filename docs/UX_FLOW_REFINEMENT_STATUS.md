# UI/UX 작업 동선 간소화 적용·검증

2026-11-11 · PROJECT_CONTEXT1.40 / AC-099~102 · 기존 미커밋 UI/미리보기 개선 위에서 작업

변경사항 (5줄):
1. 준비물의 반복 이름 확인 버튼을 짧은 사진 상태와 기존 대조 정보 메뉴로 정리했다.
2. 사진 바로가기→안내→대표 사진 편집→저장만/저장 후 전송 확인으로 연결했다.
3. 후보 수량은 접힘 밖에서 고치고 별도로 확인하며 변경하면 재확인한다.
4. 평시 자동 저장 안내와 분석 단계 칩을 덜고 현재 작업·취소·실패는 유지했다.
5. 빈 목록의 0개 제어를 덜고 복귀 대상 선택과 Google AI 전송 동의를 한 창에 모았다.

제안: 새 기능·기술 제안 없음. 실제 AI 호출/사진 품질 시험·사용자 자료를 사용하는 기기 시험은 하지 않았다.

## 변경 파일과 연결

| 파일 | 적용 내용 |
|---|---|
| lib/features/trips/trip_workspace.dart | 사진 바로가기 직접 편집·확정 후 분석 UI 연결. 같은 흰색 행 안에 사진 상태 배치. 빈 필터/기록 버튼과 평시 저장 줄 생략, 오류·중복 제출·단계 guard 유지 |
| lib/features/trips/checklist_widgets.dart | 대상0의 중복 진행 요약 생략. 비어 있지 않은 목록의 직접 체크/진행률 유지 |
| lib/features/bundles/bundle_widgets.dart | 편집 대표 사진/3장 선택·현재 사진 관리와 고정 촬영/선택/저장. showBundleEditor는 명시적 분석 진행 선택을 반환하고 기본 호출은 저장만 호환 |
| lib/features/open_items/open_widgets.dart | 반복 이름 버튼 제거·짧은 상태 유지, 접힘 밖 수량 입력/독립 확인. 공통 runOpenAnalysis/reviewOpenDiscovery UI 흐름과 통합 전송 동의. 전송 취소/UID·사진/프로필/단계 guard 유지 |
| lib/features/analysis/analysis_activity_widgets.dart | 실제 단계 문장/취소·기존 스캔만 표시. 가짜 진행률·모델 변경 없음 |
| test/ 관련10파일·integration_test/multi_photo_flow_test.dart | 새 동선/수량/빈 목록/취소 회귀. 평시 문구로 기다리던 시험은 실제 버튼 활성 상태로 변경. Android 통합 시험은 실행하지 않음 |
| PROJECT_CONTEXT.md / AGENTS.md / 승인 설계·계획 | AC-099~102와 최신 동작·기존 AC-079 변경 기록. 과거 이력 보존 |

사진 확정과 외부 전송 동의를 자동화하지 않는다. 사진 저장 후 분석을 선택해도 기존 confirm 성공 뒤 별도 동의가 필요하며, 저장만/편집 취소·저장 실패에서 모델을 호출하지 않는다. 복귀 전송창은 실제 저장된 대조 이름/힌트와 선택 수/사진 수를 안내하고 이름 확인 저장 중에는 진행/뒤로 이동을 잠근다. 기존 메모/희망 수량/UID를 새 전송 본문에 추가하지 않는다.

사진 선택은 메모리의 조회 상태다. 선택/정렬/제거의 번호는 현재 초안의 같은 ID에 대응하며 원본 비율·확대·긴 변2048 디코딩/256 선택·분석1024를 유지한다. 후보 수량은 자동 합산/자동 확인하지 않고 수정 시 확인을 해제한다. 작은 화면/큰 글자는 세로 배치로 전환한다.

## 실제 검증

로그·합성 렌더·소스 해시는 Git 제외 `work/ux-flow-2026-11-11/`에 있다. 실제 사용자 사진·계정 정보를 시험 fixture에 넣지 않았다.

| 항목 | 명령/근거와 결과 |
|---|---|
| 기준 시험 | Flutter SDK 잠금 접근 제한 뒤 승인된 실행 환경에서 기존 관련13개 통과. tests-baseline.log |
| TDD | tests-task1-red.log: 새 UI 기대5개 실패→tests-task1-green.log: 관련26개 통과. tests-task2-red.log: 직접 진입3개/전체 동선1개 실패 확인 |
| 사진/저장/전체 동선 | tests-task2-photo.log:6개 통과. tests-layout-green.log:자유 후보·수량/실패·출발/복귀·구형 묶음5개 통과. 후보 dialog의 intrinsic 측정과 LayoutBuilder 충돌은 Builder/화면 크기 기준으로 수정 |
| 전송/계정 경계 | tests-flow-guards.log:전송 취소·계정/세대 변경 차단·명시적 이름 확인 후 한 동의창4개 통과. 합성/모의 AI만 사용 |
| 독립 리뷰·취소 회귀 | 읽기 전용 최종 리뷰 Important1개(응답 대기 전체에 걸린 UI 잠금). tests-cancel-red.log:2개 실패→tests-cancel-green.log:6개 통과. 취소 후 이전 SDK Future가 미완료여도 편집/인라인 동의창을 다시 열 수 있음 |
| 빈 복귀·키보드 | tests-final-related.log:10개 통과. 0대상 진행률 생략 후 대상 재포함 시 원래 체크 유지, 320px/글자2배/키보드260px에서 저장만/저장 후 분석·취소 접근을 확인 |
| 전체 호스트 | `./work/multi-photo-implementation/run_flutter_locked.ps1 test --no-pub --concurrency=1 --timeout=60s --reporter=expanded`: **521개 통과·조건부1개 제외**,3분50초. tests-full-final.log. 외부 v4 보존본 PHOTO_MIGRATION_SNAPSHOT 미지정 시험은 실행하지 않음 |
| 정적 분석 | 같은 runner의 `analyze --no-pub`: **문제 없음**,4.0초. analyze-final.log |
| 포맷/공백 | 이번 변경 Dart16개 `dart format --output=none --set-exit-if-changed`:0개 변경·정상. `git diff --check`:정상 |
| Android APK | 같은 runner의 `build apk --debug --no-pub '--target-platform=android-arm64,android-x64' --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false`: **성공**,40.2초. build.log. 기존 KGP/SDK XML 버전 안내는 남으며 패키지/SDK 설정을 바꾸지 않음 |
| 합성 렌더 | 같은 runner의 `test --no-pub --reporter=expanded work/ux-flow-2026-11-11/preview_test.dart`: **1개 통과**,10초. 390×844 점검/사진/대표 편집/후보/불변 기록5화면을 확인. 편집 사진 선택 후 실제 파일 읽기 완료까지 기다린 캡처를 사용. mock gateway 호출0·실제AI0 |

APK는 Git 제외 `work/ux-flow-2026-11-11/chaenggyeotshot-ux-flow-debug.apk`에 보관했다(165,164,047bytes). SHA256은 `eb2e471a1c6c309b2579fa4bf43103f38a2f0b148edf649b059557be9d7093f0`, apksigner verify의 signer SHA256은 기존 debug 서명과 같은 `2dad6383d0d1f2a65f83f702ce02df3750f67fcbc2432739a2187ac1259e52e6`다. 기기에 설치하거나 실행하지 않았다.

리뷰 수정은 입력창/편집창을 여는 UI 잠금과 SDK의 실제 busy를 분리한다. 요청 시작에서 UI 잠금을 해제하고 오래된 finally는 UI 작업 번호가 달라졌으면 새 잠금을 건드리지 않는다. UID/사진/분석 저장 권한의 기존 coordinator 세대를 UI 번호로 대신하지 않는다. 테스트는 완료된 SDK 후처리까지 실제 SQLite/위젯 스케줄러를 진행한 뒤 정리한다.

## 데이터 보존·미검증

- 이번 제품 변경은 표현/화면 연결5파일에 한정한다. SQLite 스키마/모델/저장소/coordinator·인증·테마·의존성/Android·Firebase 설정·모델/프롬프트를 변경하지 않았다.
- 작업 전 지문과의 비교에서 이번 UI5파일·시험/요구사항/작업 문서와 빌드가 갱신한 Git 제외 android/.gradle 캐시 외 변경과 삭제는 없다. 이전 미커밋 기록 UI·미리보기 보완·기존 검증 문서와 로컬 설정도 그대로 유지했다. 자세한 경로와 자동 캐시 변경은 source-comparison.json에 따로 기록한다.
- 실제 휴대전화/에뮬레이터 DB·사진·체크·점검 기록을 열거나 복사/갱신하지 않았다. 앱 제거·설치·초기화·자동 복원·마이그레이션은0회다. 기존 데이터 보존 범위는 저장 계층 소스 해시 및 별도 시험 DB의 회귀와 구분한다.
- DTD 발견/연결 후 hot reload를 시도했으나 연결된 실행 앱이 없어 적용할 수 없었다. 기기의 설치본이 새 UI로 업데이트됐다고 주장하지 않는다.
- 합성 렌더/모의 요청을 실제 인식 품질/속도 시험으로 해석하지 않는다. 실제 AI 호출/메일 발송/사진 품질 시험0회, 계속 보류다.
- 실물 TalkBack·손가락 조작성·Android 자동 통합·일반 앱 실행/설치·release 빌드는 이번에 확인하지 않았다. 커밋·푸시하지 않았다.
