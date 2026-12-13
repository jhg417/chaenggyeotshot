# Figma 후속 UI/UX 적용 계획

승인 [설계](../specs/2026-11-15-figma-ui-refinement-design.md)에 따라 실행한다. 기존 미커밋 최신 파일을 기준으로 파일별 소유권과 시작 사본/해시를 사용하고 다른 작업을 커밋하지 않는다.

## Global Constraints

- SQLite v12·기존 원본 사진·두 체크·중요·불변 기록·인증/저장 경계 유지. DB/모델/저장소/SDK/설정/패키지 변경 없음.
- 시스템 글꼴·파랑#345FC6·기본48dp·미리보기2048/분석1024px·AI 모델/프롬프트/40초 유지.
- 명시적 저장/전송 동의·실패 입력/UID 세대·수량 독립 확인/중복 기본 제외·저장 보호 유지.
- PC 합성/별도 시험 DB만 사용. 실물·실제 AI·사진 품질 시험/기기 설치 보류.

## Task 1: 홈·가져오기·기록 정보 위계 (root)

**Files:** trip_workspace.dart, trip_create_dialog.dart, trip_import_picker.dart, record_evidence_widgets.dart 및 관련 기존 시험/새 figma_home_info_test.dart.
**Interfaces:** 기존 AuthGateway/TripController 및 가져오기 원본 키·RecordAiResult 불변. 계정 PopupMenu와 기록의 ‘분석 정보’는 화면 상태만 소유.

- [x] 계정 메뉴의 로그아웃/저장 잠금·동명/고유 원본 표시·기록 근거/원래값 보존과 기술값 제거 시험을 먼저 추가/실행했다. Actual: RED의 예상 UI 실패9개, 컴파일 오류 없음.
- [x] 표시 위계만 개선하고 저장/내비게이션 콜백을 유지했다.
- [x] 관련 인증/기록/가져오기 회귀 실행. Actual: 최종48개 통과·모의 자료 외부 전송0.

## Task 2: 중요 표시를 메뉴로 (한 명의 implementer)

**Files:** checklist_widgets.dart, important_item_ui_test.dart, open_workspace_test.dart 및 중요 표시와 직접 관련된 시험만.
**Interfaces:** ChecklistItemTile의 기존 onImportanceChanged/busy/error/unknown/retry 속성 유지. TripDetailController는 수정하지 않는다.

- [x] 메뉴로 중요 지정·해제·저장 성공 전 표시/정렬 유지·실패/미확인/계정 전환·320dp/200% 의미 레이블 시험을 먼저 전환/실행했다. Actual: RED의 예상 UI 실패12개, 컴파일 오류 없음.
- [x] 빈 별표 제거·중요 항목 읽기 전용 별·기존 메뉴 연결·저장/오류 표현을 적용했다.
- [x] 관련 중요/체크/자유 목록 회귀 실행. Actual: 13개+28개 통과·직접 체크와 canonical 순서 불변.

## Task 3: 사진·자유 후보 전면 검토 (root가 순차 보조 작업 위임)

**Files:** bundle_widgets.dart, open_widgets.dart 및 관련 사진/후보/전송 동선 시험.
**Interfaces:** 기존 BundleEditorDialog/OpenDiscoveryDialog 외부 인자·coordinator·request snapshot·입력 검증/복원 경계 불변. Task2의 표현 변경을 소비하되 파일을 공유 수정하지 않는다.

- [x] 보통/작은 화면·큰 글자/키보드에서 전면 편집/취소·긴 후보 목록/수량/중복 동의·확대 왕복 접근 시험을 먼저 보완했다. Actual: 실제 Material 크기의 예상 RED3개를 확인했다.
- [x] 헤더/요약·스크롤 본문·확정 행동을 분리하고 대조 제목을 줄였다. 필수 경고는 숨기지 않았다.
- [x] 관련 회귀 실행. Actual: 최종7파일39개 통과·새 암묵 SDK 요청0·원본/체크/기록 유지.

## Task 4: 통합 PC 검증·독립 리뷰·문서 (root)

**Files:** 변경 Dart만 포맷, docs/FIGMA_UI_REFINEMENT_STATUS.md·PROJECT_CONTEXT·AGENTS.
**Interfaces:** 기존 locked Flutter runner·합성 flutter-tester 진입점·정상 lib/main.dart 빌드. 실제 기기 설치 없음.

- [x] 관련/전체 시험·정적 분석·변경 Dart 포맷·합성 렌더·PC hot reload·정상 APK 빌드. Actual: 최종670개 통과/외부 v4 조건부1개 제외·문제0/포맷17개0변경·19화면·PC hot reload/오류0·APK 성공.
- [x] 작업 시작 사본과 비교한 diff를 한 명의 독립 reviewer에 전달하고 발견4개를 새7개 RED→GREEN/최종 전체 회귀로 보완했다. 추가 broad 리뷰/미해결 발견 없음.
- [x] 보호 소스/설정 해시와 변경 범위·문서 링크를 확인하고 실제 결과/미검증을 보고했다. Actual: 제품 보호110개/로컬 설정1개 동일·Git 제외 빌드 캐시6갱신 구분·비밀 패턴/깨진 상대 링크0, 실제 사용자 자료 미조작.
