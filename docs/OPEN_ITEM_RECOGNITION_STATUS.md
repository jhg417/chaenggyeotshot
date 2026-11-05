# 자유 품목 발견·목록 대조 구현·검증

2026-11-02 · 사용자 승인 설계v0.1 · PROJECT_CONTEXT1.32 · BR-039/AC-081~084/OQ-14

## 변경사항 (5줄)
1. 출발 사진1~3장에서 고정6종 없이 준비물 후보를 찾고 검토 후 한 번에 등록한다.
2. 이름이 맞으면 그대로 추가하며, 중복/수량은 사용자가 직접 확인한다.
3. 복귀는 확인한 대조 이름/선택 힌트·임시 요청 키를 항목 ID에 연결해 비교한다.
4. SQLite v10은 기존23테이블을 유지하고 새8테이블만 추가하며 기록format3은 사진을 독립 복사한다.
5. 기존 블루·화이트 UI/수동 등록/원본 사진/출발·복귀 체크/판정·기록 읽기를 유지한다.

## 제안 (5줄 이내)
1. 새 제품 정책은 추가하지 않았다. 승인된20후보/20대상 한도를 적용한다.
2. 실제 사진 품질·속도·비용 시험은 계속 보류한다.

## 기능과 저장 경계

새 분석 schema3는 자유 후보의 희소 사진 관찰과 대조 대상의 완전한 사진×T키 행렬을 구분한다. 후보에 언급되지 않은 사진을 ‘확인되지 않음’으로 채우지 않는다. 초과/잘림/누락/추가 키/잘못된 타입은 전체 실패이며 자동 재호출하지 않는다. 최대20후보/20선택 항목·대조 이름80/선택 힌트160 Unicode 코드포인트·전송16KiB·응답32KiB/근거120자, 기존 Flash-Lite/MINIMAL·1536px/필요시1024·장당4MiB/총12MiB·6144token·40초를 유지한다.

후보의 원래 AI 이름/관찰, 사용자 이름/수량/메모, 원래 종합/사용자 수정과 직접 완료 체크는 별도다. 후보 수량은 기본1이며 변경 후 다시 확인한다. 이름별 추가 확인 버튼을 강제하지 않는다. 기존 항목과 후보 사이/후보끼리 중복 의심은 기본 제외하고 별도 추가 동의로만 새 ID를 만든다. 적용은 한 트랜잭션이며 같은 배치/입력 재시도는 기존 영수증을 반환한다.

복귀는 같은 여행의 현재 복귀 대상 목록이다. 수동 항목도 대조 이름을 확인해 포함하며20개를 넘으면 사용자가 이번 대상을 고른다. 외부 전송 전에 실제 대조 이름/힌트를 표시한다. DB ID/UID/전체 메모/체크/희망 수량은 AI 본문으로 보내지 않는다. 요청별 임시 키와 저장한 ID/revision으로 결과를 연결한다.

전체 대상의 동명 그룹에 빈/중복 힌트가 있으면 그룹 전체의 원래 대조 종합을 불확실로 제한한다. 원래 사진별 응답은 보존한다. 대상/대조/그룹 변동은 관련 단계의 맥락 버전을 증가시키며 오래된 결과는 수정/복원할 수 없는 이전 참고값으로 남는다. 되돌려도 자동 부활하지 않는다. 일반 이름/수량/메모 편집은 대조 정보와 직접 체크를 바꾸지 않는다. 수량/메모/직접 체크만으로는 분석 맥락 버전을 증가시키지 않는다.

기존 BundleCoordinator의 busy/세대/사진 편집/미저장 응답/UID 경계를 공유한다. 저장만 실패하면 받은 결과만 다시 저장하고 SDK 호출0회다. AI 비활성 gateway도 새 인터페이스를 제공해 보관된 자유 판정/대조 정보를 조회할 수 있다. 구형 schema1/2·6종 enum/CHECK와 기록format0/1/2는 호환 읽기·회귀용으로 유지하며 새 형식으로 소급 변환하지 않는다.

v10 새 테이블은 open_item_profiles/open_analysis_runs/open_analysis_subjects/open_photo_findings/open_analysis_item_results 및 inspection_record_open_evidence/inspection_record_open_photos/inspection_record_open_items다. 기존23테이블의 열·값·ID/UID·DDL/인덱스/시퀀스를 재작성하지 않는다. 단일 사진 조회로 묶음 전환/사진 재선택을 강요하지 않고 빈 확정 묶음에서 단일 사진을 부활시키지 않는다.

format3은 표시한 항목별 구형 단일/묶음·자유 발견/대조·미분석/오래된 참고값의 실제 출처/원본 이름/수정/근거/시각과 당시 체크를 불변 복사한다. 현재 확정 사진만 기록별 독립 복사하며 과거 사진의 원시 참조를 새 사진의 근거로 바꾸지 않는다. 여행 삭제 후 기록 보존, 기록 단독 삭제 시 현재 상태 유지·모든 UID/family/활성 파일 보호와 참조 조회 실패 시 정리 생략을 유지한다.

## 주요 파일

- lib/features/open_items/: 새 모델/parser·gateway 경계·저장·공통 coordinator 확장·화면·기록 저장.
- lib/features/analysis/{analysis_gateway,firebase_analysis_gateway}.dart: 설정 유무와 무관한 새 인터페이스, 기존 SDK/Auth/App Check 연결.
- lib/features/trips/{trip_repository,trip_workspace,checklist_widgets,return_review_*}.dart: v10 마이그레이션·단계 맥락 hooks·기존 목록/복귀 확인창 연결.
- lib/features/bundles/bundle_coordinator.dart, bundle_record_store.dart 및 features/records/: 공통 잠금/구형 읽기·혼합 기록/독립 파일 보호.
- test/open_*.dart, test/support/open_v9_fixture.dart, integration_test/open_items_test.dart: 새 경계·기존 자료 보존·Android 별도 DB 시험.

## 실제 검증

실행기는 기존 work/multi-photo-implementation/run_flutter_locked.ps1이다. 설치 SDK lockfile 접근 때문에 실행 시 필요한 샌드박스 권한을 사용했고 SDK 원본/패키지·제품 설정은 바꾸지 않았다. 긴 로그와 시작 사본/해시는 Git 제외 work/open-item-implementation에 보관한다.

| 명령/확인 | 실제 결과 |
|---|---|
| test --no-pub --concurrency=1 --reporter expanded | 최종426개 통과·조건부1개 skip·실패0, 2분49초(full-tests2.log). skip은 PHOTO_MIGRATION_SNAPSHOT이 없는 실제v4 복사본 추가 시험이며 v9→10 보존 시험은 별도 통과 |
| analyze --no-pub | No issues found·exit0(analyze-final.log) |
| test --no-pub --reporter expanded test/open_coordinator_test.dart test/open_migration_test.dart test/unavailable_analysis_gateway_test.dart | 최종7개 통과. 미저장 응답/SDK0회 저장 재시도·별도DB 마이그레이션/실패 롤백·비활성 gateway 확인(focused-final.log) |
| 설치 SDK dart format --output=none --set-exit-if-changed 변경 Dart 파일 | 51파일0변경·exit0(format-final.log) |
| Android test --no-pub --no-uninstall --device-id=emulator-5554 --reporter=expanded --timeout=120s integration_test/open_items_test.dart | 2개 통과. 별도 시험 DB·합성3장·모의 응답만 사용. v9 모든23테이블 값/DDL/인덱스/시퀀스 보존·새8테이블, 자유 생성→목록 ID 대조→직접 체크→독립 기록/여행 삭제 후 보존·기록 단독 삭제 |
| 실제 Android 보존본 before | DB v9/23테이블·사진5개, 기기/PC SHA-256 일치·무결성ok/FK위반0. 인증 파일/토큰 수집 없음 |
| build apk --debug --no-pub --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true | 일반 debug APK 빌드 성공·adb install -r 성공(build-final.log). 새 실행 옵션/패키지/제품 설정 없음 |
| Dart MCP hot_restart / get_runtime_errors | hot restart 성공·실행 오류 없음. 실제 기존 계정/여행 목록·출발 사진 바로가기·3사진/자유 후보 버튼·접힌 기존 대조 배치 확인. 기존 체크/목록/사진 편집·AI 실행은 하지 않음 |
| 실제 보존본 after1 비교 | v9→v10, 기존23테이블 모든 열/값/ID/UID·체크/대상/전용·원본/수정 판정·기록·사진 참조와 DDL/인덱스/시퀀스 동일. 사진5개의 경로/바이트 동일·새8테이블은 비어 있음·무결성ok/FK위반0. 앱 다시 실행 완료 |

## 검증 중 발견·해결

- 독립 리뷰가 AI 비활성 실행에서 구형 UI로 돌아가는 문제를 찾았다. UnavailableAnalysisGateway도 새 인터페이스를 유지하도록 수정하고 호출 차단/조회 경로의 회귀 시험을 추가했다.
- 최초 전체 시험은 실행 도중 gateway 보완 파일이 갱신되어 기존 컴파일 상태의 해당1시험이 실패했다. 새 코드에서 해당 시험을 포함한 전체 재실행426통과와 최종 관련7개 통과로 확인했다.
- Android 최초 흐름 시험에서 합성 사진 토큰을 두 단계에서 재수입해 충돌했다. 시험 토큰을 단계별로 분리한 후2개 모두 통과했다. 실제 사용자 사진/DB는 삭제하거나 초기화하지 않았다.
- 기존 마이그레이션 시험의 현재 버전 기대값만10으로 갱신했다. v9 fixture와 실패 롤백 기대값은 유지한다.

## 미검증·인계

실제 외부AI/사진 품질/속도/비용/메일 요청은0회다. 실제 인식의 누락·중복 묶기·동의어/외형 매칭·잘림 품질을 합격으로 주장하지 않는다. 사진 품질 시험은 사용자 요청으로 계속 보류한다. 실물 Android·실제 TalkBack·다른 OS 버전은 미검증이며 작은 화면/큰 글자/키보드는 호스트 위젯 시험과 구분한다. 기존 KGP 이행 안내는 의존성 경고이며 이번 범위에서 새 패키지·SDK·인증 설정을 변경하지 않았다. 커밋/푸시는 하지 않는다.

## 보존·리뷰 근거와 인계

work/open-item-implementation/device-preservation/comparison-after1.json은 기기/PC 해시·기존23테이블/사진5개 비교 근거다. DB 파일의 물리 바이트 동일과 테이블 값 동일을 혼동하지 않는다. 전체 읽기 전용 독립 리뷰가 확인한 P2 1건은 위 gateway 수정과 재검토로 해결했고 미해결 지적은 없다.

이번 변경은 시작의390파일 해시/관련 사본과 비교하며 과거 미커밋 기능 변경 전체와 구분한다. source-audit.json/task-delta.patch에 이번 차이를 기록한다. 원래 pubspec/잠금·bootstrap/app·인증 UI·테마·사진 원본 저장·Android 설정은 유지했다. UI 디자인 채팅은 기존 색/배치/사진 원본 비율을 유지하면서 ‘사진 대조 정보’, 새 대상 선택/전송 확인, 후보 수량 확인, 재분석 필요/이전6종 참고 표식을 보존하면 된다. 향후 UI 수정에서도 원본/사용자 수정/직접 체크와 사진 시점·출처를 구분한다.
