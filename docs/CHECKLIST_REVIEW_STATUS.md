# 사진 후보 상세·복귀 체크 확인

2026-10-31 · v0.4 · 구현·전체 회귀·Android·일반 앱 실행·기기 보존 검증 완료

사용자 요청으로 출발 후보의 상세를 행 아래 펼치고 복귀 분석 후 직접 체크 확인 창을 제공한다. [설계](superpowers/specs/2026-10-31-checklist-review-design.md), PROJECT_CONTEXT1.19 FR-027·BR-034·AC-059~061을 따른다.

## 사용 흐름

1. 출발 사진에서 준비물 찾기 → 후보는 간결한 요약으로 표시. 화살표를 누르면 해당 행 아래 이름/수량/메모/근거/별도 추가가 펼쳐진다. 접어도 입력은 유지한다.
2. 출발 기존 목록 대조는 접힌 `기존 목록과 사진 대조(선택)` 안에 있다. 이미 등록한 목록의 사진 판정을 확인할 때 사용한다.
3. 복귀 사진 분석 성공 → `복귀 체크리스트 확인`. 전체 복귀 대상과 사진 판정을 참고하고 직접 선택/해제 → `복귀 체크 저장`.
4. 기존 직접 체크를 초기값으로 사용한다. AI가 확인한 항목도 자동 체크하지 않는다. 취소는 저장하지 않는다. 수동 `체크리스트 한 번에 확인`으로 다시 열 수 있다.

## 보존·검증

SQLite v7 구조·기존 출발 체크/물품 속성/대상/전용·UID/ID·사진·원래/수정 판정·불변 점검 기록을 유지한다. 변경한 복귀 체크만 원자적으로 저장한다. 실제 수행 결과는 검증 완료 후 아래에 기재한다.

- 구현 전 기존211개 통과, 조건부1개 건너뜀. 같은 실행에서 신규 후보 위젯3개가 예상대로 실패해 RED를 확인했다.
- 전체 `./work/run_flutter.ps1 test --no-pub --reporter=expanded`: **234개 통과·조건부1개 건너뜀**. 기존211개와 신규23개(후보3·저장소7·컨트롤러5·복귀 화면8)를 포함한다.
- `./work/run_flutter.ps1 analyze --no-pub`: **문제 없음**. 사용하지 않는 import2개 및 helper 내부 mounted를 분석기가 추적하지 못하는 경고3개를 정리한 뒤 재실행했다.
- `./work/run_flutter.ps1 test --no-pub --no-uninstall --device-id=emulator-5556 integration_test/return_review_test.dart`: **Android1개 통과**. 모의 분석 성공→자동 확인 창→기존 체크 초기값→명시적 전체 선택/저장→재연결 유지. 출발 체크·속성/대상/전용·사진·기존 기록의 전체 값 보존 확인.
- 같은 옵션으로 기존 departure_discovery2·analysis1·return_checklist2·inspection_record2·photo_input1: **고유 Android8개 통과**. 첫 실행은 복귀 화면1개에서 새 버튼 높이로 늦게 생성되는 행을 스크롤하지 못해 실패했고, 행 스크롤/탭 중앙 표시를 보강한 최종 복귀 재시험2개는 모두 통과했다. 기존 출발/분석/기록/사진 시험 결과와 합해 새 기능 포함 고유9개다.
- 변경 Dart17개 최종 포맷 검사:0변경. 첫 검사에 존재하지 않는 시험 파일 경로가 포함돼 재실행했으며 실제 파일17개로 확인했다.
- 독립 코드 검토 및 초기 overview 캐시가 없는 성공 콜백 경계 재검토: 확정 P0/P1/P2 없음. 실행 검증과 구분한다.
- 실제 외부 AI 요청은0회다. 기존 기본 모델·AI 연결 설정·사진 입력·SQLite 스키마/인증 방식/테마·의존성은 변경하지 않았다.
- 마지막 소스 상태에서 전체234개/조건부1개 및 정적 분석을 다시 실행해 통과했다.
- `./work/run_flutter.ps1 build apk --debug --no-pub --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true`: 일반 debug APK 빌드 성공. 기존 플러그인 KGP 이행 안내는 남아 있으며 이번 변경의 오류는 아니다.
- 원래 emulator-5554에 `adb install -r` 성공, `am start -W` 정상 실행. 일반 앱 attach 후 **hot restart1,410ms** 확인. 별도 VM 연결 재시도 안내가 있었으나 실제 재시작과 화면 검증은 성공했고 attach 도구는 종료했다.
- 실제 화면에서 기본 접힌 출발 대조·사진 목록 생성·수동 추가, 복귀 확인 창/전체 선택/저장 버튼 표시를 확인하고 **취소만** 눌렀다. 실제 AI 요청·직접 체크·저장은 실행하지 않았다. 개인 UI XML을 PC에 저장/출력하지 않았다.

## 실제 자료 보존

이전 사용자 명시 승인에 따라 Git 제외 `work/checklist-review/device-preservation/before`·`after1`에 DB와 앱 전용 사진만 보존했다. 인증 preferences/토큰·전체 AVD는 복사하지 않았다.

- 원래 기기 자료: SQLite v7, 여행1·준비물5·사진2·AI 분석2/판정8·출발 발견1/판정6·종류 연결4·점검 기록0.
- 업데이트/hot restart/읽기·취소 검증 전후 **12테이블 전체 열/값·스키마/인덱스·ID 시퀀스 동일**, 새 테이블0, 보관 사진2장 바이트 동일.
- 기기↔PC SHA-256 일치, integrity_check/foreign_key_check 정상. 기존 로그인과 여행 화면 유지. 마지막 앱 재실행도 성공.
- 실제 기록은0건이므로 비어 있지 않은 사용자 기록 보존의 직접 증거는 아니다. 해당 경계는 기존 기록이 있는 Android fixture와 기존 기록 회귀에서 검증했다.

## 변경 파일과 경계

| 영역 | 변경 |
|---|---|
| analysis/discovery_widgets.dart | 기본 접힌 후보·독립 화살표/48dp·입력 유지·숨은 오류 펼침. 기존 중복/선택 정책 유지 |
| analysis/analysis_widgets.dart | 출발 대조 접기/역할 설명, 복귀 결과 저장 성공 후 callback·재시도/늦은 단계 가드 |
| trips/return_review_models.dart·return_review_store.dart | 전체 대상 검토 snapshot과 optional 저장 interface. 새 테이블 없이 복귀 체크 변경분만 트랜잭션 |
| trips/trip_repository.dart·trip_detail_controller.dart | 저장 연결, 발급 검토 identity/세대/UID, session.mutate·성공 후 갱신 |
| trips/return_review_dialog.dart·trip_workspace.dart | 복귀 확인/전체 선택·해제/일괄 저장·취소/실패 유지, 수동 재열기·페이지/단계 가드 |
| 관련 시험·문서 | 기존 상호작용 시험을 접힌 영역에 맞춰 보강하고 새 저장/화면/Android 시험 추가 |

지원 외 수동 항목도 확인 창에 포함한다. 사진/판정은 고정 참고 snapshot이며 변경 시 오래된 검토 저장을 막는다. 변경하지 않은 항목의 동시 체크는 덮어쓰지 않는다. 같은 입력 재시도에서 새 AI 호출은 없다.

## 검증 중 발견·해결

- 초기 메모리 사진 overview가 아직 없을 때도 DB에는 유효한 사진이 있어 분석이 성공할 수 있다. 분석 전 캐시의 photoId를 필수로 삼지 않고 coordinator의 요청 검증과 성공 후 부모/저장소 snapshot 검사로 현재성을 확인했다. 실제 성공 후 창 시험으로 검증했다.
- 위젯 시험의 하단 버튼에 가려진 탭 좌표는 중앙으로 스크롤한 후 누르도록 수정했다. SQLite 비동기 정리도 시험 본문 종료 전에 완료해 모의 시계의 남은 타이머/잠금 문제를 해소했다. 제품 저장 정책을 완화하지 않았다.
- 후보 화살표를 체크 타일의 merged semantics에서 분리해 독립 버튼/펼침 상태/터치 영역을 검증했다.
- 기존 Android 복귀 시험은 새 확인 버튼으로 늘어난 높이를 반영해 복귀 전용 행과 출발 탭을 실제 보이는 위치로 스크롤한 뒤 기존 표시·출발 제외 검증을 그대로 수행한다.

## 남은 확인

실제 사진 재인식 품질·TalkBack 실기기 시험은 이번 범위에서 실행하지 않았다. 최종 지원 품목 합격과 구분한다. 현재 점검 기록은 수동 체크 snapshot이며 사진/AI를 포함한 기록 확장은 후속 범위다. 기능 개발/UI 채팅은 새 return_review_dialog와 AnalysisSection의 성공 callback, trip_workspace의 수동 진입점·세대 guard를 유지한다. 추가 패키지·Firebase 설정·DB 마이그레이션 인계는 없다.
