# 출발 사진 목록 생성·복귀 대조 구현 결과

2026-10-31 · 사용자 승인 v0.3 구현·검증 완료

출발 분석 전에 준비물/종류를 등록해야 했던 흐름에 **사진에서 후보6종 목록 초안 생성 → 검토 후 선택 항목 일괄 추가**를 추가했다. 복귀는 같은 여행의 현재 목록과 대조한다. [승인 설계](superpowers/specs/2026-10-31-departure-discovery-design.md), [구현 계획](superpowers/plans/2026-10-31-departure-discovery.md), PROJECT_CONTEXT1.18의 FR-026·BR-033·AC-051~058을 따른다.

## 사용 흐름

1. 여행의 출발에서 사진 촬영/선택 → 미리보기 → **이 사진 사용**.
2. **사진에서 준비물 찾기** → 외부 전송 안내 확인. 준비물0개/종류 미지정이어도 후보6종 전체를 분석한다.
3. 검토 화면에서 이름·수량·메모·선택을 확인하고 **선택 N개 추가**. seen은 기본선택, uncertain과 동종/동명은 기본미선택, not_seen은 자동 등록 후보에서 제외한다. 수량 기본1은 사진으로 센 값이 아니다.
4. 동명/동종의 별도 항목이 필요하면 해당 후보의 별도 추가에 명시적으로 동의한다. 후보끼리 같은 이름으로 편집한 경우도 각각 동의해야 한다.
5. 실제 수납 후 출발 체크를 직접 한다. 복귀에서는 생성/수동 항목의 현재 복귀 대상을 사진과 대조하거나 수동 점검한다. 새 생성 항목은 종류가 함께 저장돼 복귀 종류 재지정이 필요 없다.

기존 **준비물 추가**·등록 목록 대조·미완료 필터/진행률·자동 저장·판정 수정/원래 값 복원·사진 입력/확대/교체·불변 점검 기록은 유지한다. 복귀에서 물품을 자동 추가하거나 사진으로 두 체크를 변경하지 않는다.

## 변경과 보존 경계

| 파일/영역 | 변경 |
|---|---|
| discovery_models/repository/store.dart | 발견 배치/검토 snapshot/선택/영수증, SQLite v7 새2테이블·제약/인덱스, 원자적 항목/종류/출처/적용 기록 |
| analysis_models/store.dart | comparison/discovery 출처 구분. 기존 단계 성공 판정 우선+새 항목의 유효 출발 발견 출처 fallback, 출처별 수정/복원 |
| analysis_coordinator.dart | 빈 목록 발견·공유 busy/UID 세대·취소/늦은 결과·로컬 저장만 재시도·검토 핸들·원자적 추가 연결 |
| analysis_widgets/discovery_widgets.dart | 출발 발견·후보 검토/편집/별도 추가, 기존 대조/복귀·판정 의미 유지. 기존 테마 사용 |
| trip_repository.dart / trip_workspace.dart | v7 생성/업그레이드·저장소 연결, 추가 성공 후 목록/집계 갱신·안전한 화면 종료 |
| 시험/문서 | 새 모델2·저장15·마이그레이션7·발견 coordinator25·발견 UI13·Android2. 기존 시험7파일의 현재 DB 기대값만6→7, 관련 문서/요구사항 갱신 |

- SQLite v7은 departure_discovery_batches/departure_discovery_kinds2테이블/인덱스만 추가한다. 기존9업무 테이블 및 android_metadata·DDL/인덱스·ID 순서·행은 재작성하지 않는다.
- 새 항목은 두 체크false·복귀 대상true·복귀 전용false다. 기존 항목/체크/대상/전용·사진·원래 판정/수정·기록을 덮어쓰지 않는다. 같은 배치/동일 입력 재시도는 기존 영수증만 반환하며 적용 후 삭제된 항목을 부활시키지 않는다.
- 동일 입력은 새 암호 패키지 없이 정규화 JSON apply_payload_key로 비교한다. 보안 해시/서버 멱등성을 제공한다고 설명하지 않는다.
- Firebase Auth·AI SDK gateway/모델·기본 AI 활성화 설정·PNG 변환·사진 파일 저장소·공통 테마·기존 trip/record controller·의존성은 그대로다. 기본 gemini-3.5-flash-lite/MINIMAL·40초·자동 생성 재요청0회다.
- 이번 검증은 모의 SDK이고 실제 외부 AI 생성 호출은0회다. 과거 실사진3장9.536~11.114초·18/18 존재 판정 일치는 이 자동 등록 기능의 새 인식 시험 결과로 재사용하지 않는다.

## 실제 검증 명령과 결과

이 환경은 일반 flutter.bat 대신 같은 SDK를 호출하는 Git 제외 work/run_flutter.ps1을 사용했다.

| 실제 수행 | 결과 |
|---|---|
| 구현 전 `./work/run_flutter.ps1 test --no-pub` |149개 통과·조건부1개 건너뜀 |
| 새 모델/저장/마이그레이션·coordinator·UI의 red→green 시험 |총62개 신규 host 시험. v1~v6 보존·DDL롤백·원자성/영수증·UID/ABA·출처 ID 충돌·후보/키보드·실SQLite 동명 추가 포함 |
| 최종 `./work/run_flutter.ps1 test --no-pub` |**211개 통과·조건부1개 건너뜀** |
| 최종 `./work/run_flutter.ps1 analyze --no-pub` |문제 없음 |
| 변경 Dart23파일 `dart format` 및 최종 확인 |포맷 적용. 기존 시험7파일은 전후 비교에서 현재 DB 기대값 교체만 존재 |
| `./work/run_flutter.ps1 test --no-pub --no-uninstall --device-id=emulator-5556 integration_test/departure_discovery_test.dart` |**Android 새2개 통과**: v6→v7 모든 기존 값/DDL/인덱스/ID·원래 판정/수정·영수증·기록; 빈 목록 발견→후보 편집/추가→출발 체크→복귀 대조→재연결/사진 유지 |
| 같은 옵션으로 integration_test/analysis_test.dart / return_checklist_test.dart / inspection_record_test.dart / photo_input_test.dart |**기존 Android6개 통과**: 분석 수정/복원1·복귀2·기록2·사진1. 모두 별도 시험 DB·모의 AI |
| `./work/run_flutter.ps1 build apk --debug --no-pub --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true` |일반 debug APK 빌드 성공. 기존 KGP 이행 안내는 남음 |
| 원래 기기5554 `adb install -r` / `am start -W` |데이터 유지 업데이트·일반 앱 실행 성공. 제거 fallback/DB초기화 없음 |
| 일반 앱 attach와 hot restart |1,278ms 및1,213ms 확인. attach의 별도 연결 재시도 로그는 최종 도구 연결을 종료해 정리했으며 실제 앱 미처리 오류로 해석하지 않음 |
| 실제 화면 읽기 검증 |기존 로그인/나의 여행 유지. 기존 여행을 열고 스크롤해 **사진에서 준비물 찾기**와 **준비물 추가** 표시 확인. 생성/체크/저장 버튼은 누르지 않음. 개인 UI XML을 PC에 저장/출력하지 않음 |

조건부1개 건너뜀은 선택적인 과거 사용자 보존본 마이그레이션 시험이다. 통과로 세지 않는다. 위 Android8개는 새로 실행한 결과이며 과거 검증을 재사용한 숫자가 아니다.

## 발견한 오류와 보완

- 정상 추가 후 검토창 정리에서 잘못된 취소 안내: 실제 활성 요청/미저장 결과와 idle 검토 권한 정리를 구분했다. 완료/실패 원래 안내를 보존하고 회귀 시험을 추가했다.
- 화면 해제 중 동기 알림으로 widget tree locked: 무알림 취소로 세대/검토 권한을 즉시 무효화하면서 알림/재조회는 하지 않는다. 단계 탭의 생성 영역 해제와 실제 여행 종료를 구분했다. Android 재시험2개 통과로 확인했다.
- 320×568·글자2배·키보드300px에서24px overflow: 새 검토창 제목을 기존 폼 스크롤 안으로 옮겼다. 고정 버튼/48dp·기존 테마를 유지하고 시험 조건을 완화하지 않았다.
- 후보끼리 동명 편집 시 중복 승인 경로 부재: 양쪽 기본 제외·각각 명시 동의 UI를 추가했다. 실제 SQLite UI 시험에서 서로 다른2 ID/두 체크false를 확인했다.

저장소 독립 검토와 전체 기능 검토를 수행했고 위 중요 지적을 보완한 최종 재검토에서 추가 중요 지적은 없었다. 코드 검토는 실행 시험과 구분한다.

## 실제 사용자 자료 보존

사용자 명시 승인에 따라 **DB와 앱 전용 사진 경로만** Git 제외 work/departure-discovery/device-preservation/before·after1에 보존했다. 인증 shared preferences/토큰·전체 AVD는 복사하지 않았다.

- 기존 Pixel_9_Pro / emulator-5554: v6, 여행1·준비물2·기존 종류 연결1·AI분석1/판정1·사진1·기록0. 앱 정지 후 일관된 보존본을 확보했다.
- 일반 APK 업데이트/hot restart 뒤 v7: **기존10테이블 전체 열/모든 값·DDL/인덱스·ID 순서 일치, 보관 사진1장 바이트 일치**. 새2테이블만 추가됐고 둘 다0건이다.
- 각 보존본의 기기↔PC SHA-256, SQLite integrity_check/foreign_key_check 정상. 기존 로그인과 여행 UI 유지. 새 발견을 실제 실행해 사용자 항목을 추가/변경하지 않았다.
- 실제 기록이0건이므로 비어 있지 않은 사용자 기록의 원본 대조 증거는 아니다. 해당 경계는 native fixture의 기존 기록7 보존/여행 삭제 독립성과 회귀 시험으로 확인했다.
- 전용 시험 AVD5556은 이전에 만든 별도 테스트 디스크를 사용했고 시험 후 종료했다. 원래 AVD의 재생성·앱 제거·사용자 DB 초기화는 하지 않았다.

## 남은 검증과 UI 채팅 인계

최종 지원 품목4~6종·다양한 조명/가림/유사 물체의 실제 정확도·실물 휴대전화/권한·TalkBack/외장 키보드·프로젝트 보안 강제/운영 조건은 별도다. 사진/AI를 포함한 시점별 점검 기록 확장은 아직 후속이며 현재 snapshot_format=1 기록을 AI 기록으로 설명하지 않는다.

UI 채팅 공유 파일은 trip_workspace.dart, analysis_widgets.dart, 새 discovery_widgets.dart다. 공통 테마/기존 준비물 행/사진 UI 파일은 바꾸지 않았고 기능 연결/새 검토 폼만 추가했다. 동종/동명 기본 제외·개별 별도 추가·수량1·판정과 완료 체크 분리는 디자인 변경 때도 유지한다. 기존 미커밋 변경을 보존했으며 커밋/푸시하지 않았다.
