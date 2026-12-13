# UI 간소화 적용·검증

2026-11-08 · PROJECT_CONTEXT1.39 / AC-096~098 · 기준3371a0b

변경사항:
1. 점검 상단은 단계·완료 수와 얇은 진행률만 우선 표시한다.
2. 준비물 사진 상태는 짧게, 근거·수정/복원과 구형 판정은 펼쳐 확인한다.
3. 사진 전체 비율/확대/번호 선택은 유지하고 중복 안내·시각 표시와 버튼 강조를 줄인다.
4. 후보 선택과 수량 확인은 따로 보이며, 입력·근거는 상세에 유지한다.
5. 기록은 당시 목록부터 보여주고 사진/AI를 펼친다. 같은 이름은 안정된 항목 번호로 연결한다.

제안: 추가 기능·패키지·저장 정책 제안은 없다. 사진 품질 시험·추가 AI 호출은 계속 보류한다.

## 구현 범위

| 파일 | 변경 |
|---|---|
| lib/features/trips/checklist_widgets.dart | 중복 완료 문장/안내를 한 요약으로 압축. 진행률의 직접 체크 의미·키·항목 체크/수정 메뉴 유지. 복귀의 출발 참고/전용 상태는 이름·수량 블록에 배치 |
| lib/features/trips/trip_workspace.dart | 사진 바로가기의 반복 안내 삭제. 하단 수동 추가는 테두리, 기록 저장은 텍스트 버튼. 위치/콜백·저장 중/보호 상태 조건 유지 |
| lib/features/open_items/open_widgets.dart | 사진 분석 영역의 주요 버튼 강조 일관화, 후보 이름/판정 압축·별도 수량 확인 유지. 이름 확인 중복 문구 제거. 구형 사진은 ‘이전 참고’ 펼침, 현재/이전/수정 상태와 기존 편집/복원 경계 유지 |
| lib/features/bundles/bundle_widgets.dart | 대표 사진의 중복 미리보기 번호 문장 제거. 편집의 출처/시각은 사진 정보에, 번호는 관리 메뉴 옆에 유지. 원본 비율·확대/선택·편집/취소와 앞선 디코딩 긴 변 제한 유지 |
| lib/features/records/record_pages.dart | 흰 목록/구분선·대상 목록 우선, 사진/AI 상세를 아래 펼침. 항목 ID로 기존 불변 판정 조회, 중복 이름에만 원래 기록 순서 번호/메모/당시 체크 제공. 필터로 번호를 바꾸지 않음 |
| lib/features/records/record_evidence_widgets.dart | 기록 요약과 상세의 요청 상태 한국어 표기를 공유. 취소/중단/폐기를 실패 코드 유무로 오분류하지 않음 |
| lib/features/records/save_record_dialog.dart | 사진 포함 수/미완료/미저장 경고·오류·명시적 제외·저장/취소는 유지, MiB/판정 통계/사본 설명만 저장 상세로 이동 |

여행·준비물 ID/UID/속성·대상/전용·두 체크·사진/분석/기록의 저장 계층, 인증/세대, 모델/프롬프트/타임아웃·외부 전송 동의는 변경하지 않았다. SQLite v10/31테이블·schema3/기록format3·구형 호환·원본·분석1024px·미리보기2048px를 유지한다. 테마/패키지/Android 설정은 수정하지 않았다.

## 검증

임시 도구/로그·합성 렌더와 기기 보존본은 Git 제외 `work/ui-simplification-2026-11-08/`에 둔다. 테스트는 합성 파일·별도 DB·모의 gateway이며 실제 인식 품질 증거가 아니다.

| 항목 | 실제 결과 |
|---|---|
| 먼저 실패 확인 | tests-red.log: 새 요약/중복 미리보기/기록 접힘/수량 문구4개 실패·21개 통과. tests-duplicate-red.log: 중복 기록 대응1개 실패. tests-record-state-red.log: 상태 구분4개 실패 확인 후 구현 |
| 관련 회귀 | tests-focused-final.log:18개 통과(기록·자유 품목 workspace/수정·복원·묶음 workspace·복귀·사진). 뒤에 추가한 중복/상태 시험은 최종 전체 시험에 포함 |
| 전체 호스트 | `./work/multi-photo-implementation/run_flutter_locked.ps1 test --no-pub --concurrency=1 --timeout=60s --reporter=expanded`: **513개 통과·조건부1개 제외**, 3분54초. 외부 v4 보존본 PHOTO_MIGRATION_SNAPSHOT 미지정 조건부 시험은 실행하지 않음 |
| 정적 분석 | `./work/multi-photo-implementation/run_flutter_locked.ps1 analyze --no-pub`: **문제 없음**, 4.3초. 자동 수정 안 함 |
| 변경 파일 포맷/공백 | 변경 Dart17개 `dart format --output=none --set-exit-if-changed`:0개 변경·정상. `git diff --check`:정상 |
| 합성 렌더 | `./work/multi-photo-implementation/run_flutter_locked.ps1 test --no-pub --reporter=expanded work/ui-simplification-2026-11-08/preview_test.dart`: **1개 통과**,10초. 390×844 실제 Flutter 출발 점검·사진·후보·기록4화면을 렌더/육안 확인. 합성 파일/별도 DB만 사용·mock gateway 호출0. 초기 렌더 도구의 nullable/SQLite 대기 문제는 work에서 수정했고 제품 오류로 보고하지 않음 |
| 일반 APK/서명 | `./work/multi-photo-implementation/run_flutter_locked.ps1 build apk --debug --no-pub --target-platform android-x64 --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false`: **성공**,10.6초. 기존 KGP 이행 안내 유지. `apksigner verify --print-certs`:정상·기존 debug SHA256 서명과 일치 |
| 에뮬레이터 업데이트/실행·보존 | emulator-5554/user0/기존 설치 확인→앱 정지·허용된 DB/사진 로컬 보존본·해시→직접 `adb -s emulator-5554 install -r --user 0 <검증 APK>`: **Success**. 일반 앱 실행·기존 여행/출발/복귀 화면 관찰 후 재정지/전후 비교·재실행. 제거/초기화/자동 복원/Flutter 설치 fallback 없음 |

일반 APK의 SHA256은 `1584306a4b30023ef92be5e7ee6af9f84dfbb0e05ea161c9c926483c327e4fb9`, signer SHA256은 `2dad6383d0d1f2a65f83f702ce02df3750f67fcbc2432739a2187ac1259e52e6`다. 원래와 같은 AI 활성 일반 진입점이며 실제 생성은 실행하지 않았다. 시작/화면 조회 후 read-only VM/로그 감사에서 진단 시험 확장 없음·실행 오류0·AI 생성 시작0을 확인했다. 토큰 값/VM 표현식/인증 저장소는 조회하지 않았다.

실제 에뮬레이터 **SQLite v10의31개 원래 테이블 전체 값·DDL/인덱스·시퀀스가 동일**, 새 테이블0개·현재/기록 **사진5개 바이트 동일**이다. DB integrity/foreign key 검사와 PC/기기 해시를 확인했다. `device-preservation/comparison-after1.json`에 비교 결과를 보존한다. 실제 여행·준비물·출발/복귀 체크·사진 참조·점검 기록 전체 행이 이 비교에 포함된다. 실제 데이터의 CRUD/체크/기록 저장·삭제·분석은 하지 않았다.

작업 전 소스 지문과의 최종 비교는 예상19개(UI7/시험10/공통 문서2)만 변경·새 승인/계획/상태 문서3개·삭제0·기타260개 동일이다. 인증·분석/프롬프트·저장소·스키마·테마·Android/의존성 설정과 이전 미리보기 상태 문서도 그대로다.

독립 읽기 전용 검토에서 중복 이름의 기록 대응, 구형 omittedUnavailable 사진 제외 안내, 취소/중단/폐기 상태 오분류, 편집 사진 번호를 보완했다. 필터 전후 같은 번호·불변 메모/체크, 구형 파일 제외, 이전 정상 판정과4개 요청 상태·접힌 기본/펼친 상세를 시험했다. 후속 검토의 남은 차단 사유는 없었다.

320px·글자2배·키보드 환경의 입력/저장/취소·사진 편집, 계정 전환·늦은 응답·저장 실패·체크 독립·사진 바이트·불변 기록은 전체 시험의 관련 회귀로 확인했다. 실제 사진이나 Firebase 생성은 테스트 fixture로 사용하지 않았다.

## 작업 경계·미검증

- 작업 전 미커밋 `AGENTS.md`/`PROJECT_CONTEXT.md`·미리보기2048px 보완·관련 시험/상태 문서를 보존했다. `.agents/`와 `work/`는 커밋하지 않았으며 이번 작업도 커밋/푸시하지 않았다.
- 실제 AI 분석·메일 발송·사진 품질 시험은0회다. 합성 렌더/모의 응답의 통과를 인식 정확도·속도 검증으로 해석하지 않는다.
- 실물 휴대전화, 실제 TalkBack 음성/외부 키보드·장시간 사용성과 release 빌드는 이번 범위에서 시험하지 않았다. 새 기능 개발은 같은 표현 위젯과 기존 callback/저장 경계를 유지해야 한다.
- Android 자동 통합 시험은 이번 표현 변경에서 재실행하지 않았다. 호스트 전체 회귀·일반 APK/에뮬레이터 관찰·실제 자료 보존 비교와 구분한다.
