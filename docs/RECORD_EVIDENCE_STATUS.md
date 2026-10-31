# 사진·AI 점검 기록 구현 보고

2026-10-31 · 승인 v0.1 RE-01~08·독립 사진 복사·SQLite v8 · 구현·호스트/Android·일반 앱/기기 보존 검증 완료

[승인 설계](superpowers/specs/2026-10-31-record-photo-ai-design.md), [구현 계획](superpowers/plans/2026-10-31-record-photo-ai.md), PROJECT_CONTEXT1.21을 따른다. 실제 완료와 미검증을 아래에서 구분한다.

## 범위

기록 당시 현재 단계 사진1장과 원래/수정 판정·직접 체크를 독립된 읽기 전용 복사본으로 저장·조회·삭제한다. 기존 블루·화이트 UI·현재 자료/두 체크·사진/분석·수동 기록을 보존하고 새2테이블만 추가한다. 실제 AI 추가 호출/모델 변경·다중 사진·클라우드 업로드는 없다.

사용자는 여러 장 촬영·중복 처리는 기록 완성 후 다음 설계로 선택했다. 후속 권장 방향은 한 점검에 사진 묶음을 연결하고 반복된 종류는 후보로 묶되 수량/동일 실물 여부를 자동 합산하지 않는 것이다. 기존 수동 항목의 별도 ID를 자동 병합하지 않는다. 이는 제안이며 아직 구현하지 않는다.

## 현재 검증

- 구현 전 기존234개 통과, 조건부1개 건너뜀.
- v8 migration RED: 현재7/기대8 실패 확인 후 구현. 파일/화면 RED도 확인.
- 실제 기기 v7 DB와 앱 사진2장만 기존 명시 승인 범위로 PC 로컬 보존, 해시·무결성/FK 정상. 인증 preferences/토큰·전체 AVD는 복사하지 않았다.
- 최종 전체 `./work/run_flutter.ps1 test --no-pub --concurrency=1 --reporter=expanded`: **272개 통과·조건부1개 건너뜀**. 기존234개+신규38개다. 첫 기본 병렬 실행은269개까지 진행한 뒤 기존 분석 UI의 비동기 DB 정리 대기로 중단했고, 해당 파일6개 분리 실행과 전체 순차 실행은 통과했다. 미완료 병렬 실행을 통과로 계산하지 않는다.
- `./work/run_flutter.ps1 analyze --no-pub`: **문제 없음**. 최초 스타일 안내10개(중괄호/생성자 필드 초기화)를 정리한 뒤 재실행했다.
- `./work/run_flutter.ps1 test --no-pub --no-uninstall --device-id=emulator-5556 integration_test/record_evidence_test.dart`: **Android2개 통과**. v7의 전체 값/DDL/인덱스/시퀀스·기존 기록 유지, comparison/discovery 출처와 원래/수정 snapshot, 현재 사진 정리/여행 삭제 후 독립 사진 유지, 기록 단독 삭제, 실제 앱 저장→기록 보기→사진 확대/읽기 전용 판정 상세를 검증했다.
- 신규 Android 화면 시험은 저장 완료 알림/확대 route의 애니메이션이 끝난 후 누르도록 시험 대기를 보강한 뒤 통과했다. 제품 상태/자료나 기대 결과를 완화하지 않았다.
- 독립 코드 검토에서 인증 프레임 전 저장과 출발 생성 상태 문구2건을 보완했다. 실제 sync A→B 및 A→B→A에서 프레임 전 커밋 거부, 삭제 대기/종료 guard의 cascade 롤백, ready/applied 문구를 검증하고 재검토에서 추가 P0~P2가 없었다.
- 같은 옵션으로 기존 departure_discovery2·analysis1·return_review1·return_checklist2·inspection_record2·photo_input1 **Android9개 전부 통과**, 새2개 포함 고유11개다. 기존 사용자 DB가 아닌 별도 시험 DB/합성 사진/모의 AI만 사용했다.
- 최종 변경 Dart34개 포맷0변경. 스타일 정리 이후 새 기록38개를 순차 재실행해 전부 통과했고 정적 분석도 재확인했다.
- `./work/run_flutter.ps1 build apk --debug --no-pub --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true`: 일반 debug APK 빌드 성공. 기존 Firebase 플러그인의 KGP 이행 안내는 남아 있다.
- 원래 기기5554의 `adb install -r`, `am start -W` 성공. 일반 앱 attach 후 **hot restart1,406ms**. 별도 VM 연결 재시도 안내가 있었지만 실제 재시작·화면 검증이 성공했고 도구 연결은 종료했다.
- 실제 앱의 로그인된 여행/출발 생성·수동 등록과 **새 기록 저장 요약의 사진/AI 포함·활성 저장 버튼**을 확인했다. 저장 창에서는 취소만 눌렀고 개인 UI XML을 PC에 저장/출력하지 않았다. 실제 AI·기록 생성·직접 체크는 실행하지 않았다.

## 실제 기기 자료 보존

기존 사용자 명시 승인 범위에 따라 `work/record-evidence/device-preservation/before`·`after1`에 DB와 app_flutter/photos만 보존했다. 인증 preferences/토큰·전체 AVD는 복사하지 않았다.

- 원래 자료 v7: 여행1·물품4·사진2·종류 연결4·비교 분석2/판정8·발견 배치3/판정18·기록0.
- 일반 앱 업데이트/hot restart/읽기·취소 뒤 v8: **기존12테이블 전체 열/모든 값·DDL/인덱스·ID 시퀀스 동일, 보관 사진2장 바이트 동일**. 새 inspection_record_evidence/inspection_record_ai_results2테이블만 추가, 실제 기존 기록이0이므로 둘 다0건이다.
- 기기↔PC SHA-256 일치, integrity_check/foreign_key_check 정상. 마지막 앱 재실행도 성공했다.
- 비어 있지 않은 실제 사용자 기록의 원본 대조 증거는 아니다. 해당 경계는 기존 기록7과 새 사진/AI 기록을 포함한 host/Android fixture에서 legacy/불변성/여행 삭제·기록 단독 삭제로 확인했다.

## 사용 흐름

1. 기존 출발/복귀 점검에서 **기록 저장**. 현재 단계의 사진·유효 AI 판정 개수와 미완료 요약을 확인한다.
2. **기록 저장/이 상태로 저장**으로 확정한다. 사진이 없어도 저장할 수 있다. 사진 보관 실패면 재시도하거나 명시적으로 **사진 제외하고 저장**한다. 유효 AI 텍스트와 직접 체크는 보존한다.
3. **기록 보기** 또는 기존 전체/여행별 기록에서 상세를 연다. **기록 사진 확대**와 **판정 상세**로 당시 사진·원래 AI·사용자 수정·근거·종류/모델/시각을 읽는다. 현재 체크/판정으로 적용하는 버튼은 없다.
4. 기존 기록에는 당시 없던 사진/AI를 붙이지 않으며 `기존 체크 기록 · 사진/AI 미포함`으로 표시한다. 파일 누락/손상은 첨부 오류만 표시하고 체크 본문/삭제는 유지한다.
5. 기록 삭제는 해당 기록과 그 전용 사진/판정만 제거한다. 현재 여행·체크·사진·다른 기록을 유지한다.

## 변경과 데이터 경계

| 파일/영역 | 변경 |
|---|---|
| record_evidence_models/repository/store.dart | immutable 첨부 DTO·optional 저장소·새2테이블·준비/확정 snapshot·출처 metadata·UID/최종 guard·영수증/조회/삭제 |
| inspection_record.dart/store.dart·trip_repository.dart | 기존 체크 SQL 공통 재사용·v8 추가 전용/legacy 머리말·목록 요약/첨부 국소 오류 |
| record_evidence_files/coordinator.dart·photo_file_store.dart | 기록 namespace·원본 pin·root별 공유 gate/활성 lease·검증된 바이트 복사·게시/정리·모든 UID 참조 보호 |
| record_controller.dart | 같은 실행의 key 재시도/실패 유지·snapshot·인증/화면 세대·삭제 위임 |
| record_evidence_widgets.dart·save_record_dialog.dart·record_pages.dart | 기존 테마 안에 요약/사진/읽기 전용 판정·명시적 제외·legacy/파일 오류·확대·삭제 안내 |
| app.dart·trip_workspace.dart | AuthGate의 기존 인증 세대 callback을 기록 작업에도 전달, 기존 route 연결과 즉시 무효화 |
| 시험/문서 | 관련 ER-01~14와 회귀, 현재 DB 기대값만8로 변경. 오래된 fixture 버전·rollback 기대값은 유지 |

기존 snapshot_format=1 제약과12테이블은 재작성하지 않는다. 새 inspection_record_evidence/inspection_record_ai_results에만 첨부와 기존 기록의 format0 표식을 추가한다. 현재 여행/물품·두 체크/대상/전용·사진/분석/수정 행을 기록 저장으로 UPDATE하지 않는다.

## 실패·수명 검증 범위

독립 복사 바이트·원본 정리 pin·새 UID 서비스 사이의 활성 token 보호, 실제 Alice/Bob 기록과 고아 정리/단독 삭제, 조회 실패 시 정리 생략을 검증했다. 실제 import stream 중간 실패의 .part 제거/동일 token 재시도, publish 첫 실패의 .ready 복구/원본 정리 후 재시도, DB child 삽입/종료 guard 실패의 전체 롤백, 응답 유실/여행 삭제 뒤 영수증 재사용을 포함한다. OS flush 오류 자체를 주입한 시험과는 구분한다.

현재 기본 모델/프롬프트/AI 제한·Firebase 설정·의존성·공통 테마는 변경하지 않았다. 외부 AI 호출은0회이며 판정 fixture는 모의 응답이다. 사진1장/단계 정책은 유지한다.

## 미검증·인계

실제 외부 AI 품질·실물 휴대폰/TalkBack·OS flush 오류 주입은 이번에 실행하지 않았다. 현재 사진 복사/기록 저장 자체는 AI 추가 요청/비용을 발생시키지 않는다. 다중 사진은 다음 설계 범위다.

다른 UI/기능 채팅은 records의 새 서비스·AuthGate 세대 callback·photo_file_store의 namespace/shared gate·상세 읽기 전용 판정/확대/에러 경계를 보존한다. 기존 Firebase 설정/의존성·공통 테마 변경은 없다. record metadata를 현재 분석/사진에서 조회 시 재생성하거나 기존 수동 항목/수량을 자동 병합하지 않는다.
