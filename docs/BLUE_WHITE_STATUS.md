# 블루·화이트 UI 적용·검증

2026-10-30. 사용자 지정 블루·화이트 시안과 [승인 범위](superpowers/specs/2026-10-30-blue-white-design.md), [계획](superpowers/plans/2026-10-30-blue-white.md)에 따른 UI 변경이다. 이전 청록색 보고는 당시의 이력이다.

## 변경 파일과 경계

- lib/theme/app_theme.dart: #345FC6 파랑·흰 표면·#F7F9FC 배경·글자/구분선/선택 색, Material 3·시스템 글꼴, 버튼·체크·필터·얇은 진행률을 공통으로 적용한다. 일반 글자와 선택 상태의 대비, 비선택 체크 경계를 구분한다.
- lib/features/trips/checklist_widgets.dart: 출발/복귀는 선택 semantics가 있는 기본 TextButton과 밑줄로 표시한다. 큰 색상 현황판을 제거하고 단계·남은 항목·직접 완료 수·5dp 진행률을 표시한다. 준비물은 흰색 Material 행이며 이름·수량·메모는 줄바꿈, 수정 메뉴와 체크는 분리한다.
- lib/features/trips/trip_workspace.dart: 지연 생성 목록의 행 간격을 얇은 구분선으로 바꾸고 사진 영역을 목록 아래로 이동한다. 하단은 흰 표면과 구분선을 사용한다. 기존 콜백·enabled·저장 상태·예외/재시도·필터·기록/추가 연결을 유지한다.
- lib/features/photos/photo_widgets.dart: 사진 영역의 흰 표면·아이콘·보조 문구를 공통 테마와 맞춘다. 촬영/선택·확대·후보·명시적 확정·교체·취소·대기/오류 콜백과 보관 경로는 유지한다.
- test/blue_white_ui_test.dart, test/checklist_design_test.dart, test/photo_ui_test.dart: 대비·평면 행·체크/메뉴·실제 필터 글자색·작은 화면·큰 글자·키보드·가로 사진 선택/취소를 검증한다.
- PROJECT_CONTEXT.md 1.11·AGENTS.md·README.md: 최신 디자인 선택과 실제 v5/사진 구현 상태를 정리한다.

FR-006~012·019~025 및 AC-004~011·018~024·029~050 관련. 새 패키지·폰트·상태 관리·AI 기능·DB 변경은 없다. 인증·UID·컨트롤러·모델·저장소·사진 coordinator/file/gateway는 수정하지 않는다.

## 실제 수행한 검증

- 변경 전 관련 기존 화면5개 통과. 새 디자인 시험2개는 청록색/카드 구현에서 실패하는 것을 먼저 확인했다.
- 최종 전체 단위/화면 **116개 통과**, 보존 v4 임시 복사본 마이그레이션 시험도 실행했다. 로그인·계정 전환·CRUD·두 체크·대상 제외/재포함·전용 물품·저장 대기/실패·불변 기록·사진 파일/저장/취소 회귀를 포함한다.
- 320×640·글자2배·키보드240px에서 이름/메모 입력·취소 후 데이터 유지, 640×320·글자2배에서 사진 선택 수단/취소 접근을 확인했다. 실제 UI 글자색을 검사하며 색상 상수 확인만으로 대비 검증을 대신하지 않는다.
- 변경 Dart7개 포맷 적용. 최종 `flutter analyze --no-pub`: 문제 없음.
- Pixel_9_Pro Android API37의 최종 통합 **5개 통과**(복귀2·기록2·사진1). 별도 시험 DB/사진 폴더·--no-uninstall 사용. 필터 색 수정 후에도 모두 재실행했다. 복귀·사진·기록 합성 PNG를 직접 보고 배치와 필터 글자 대비를 확인했다.
- 최종 일반 Firebase 설정 debug 앱의 빌드·데이터 유지 업데이트·실행과 공식 Flutter MCP hot reload 성공, runtime errors 없음을 확인했다. 위젯 트리에서 TripWorkspace 확인·AuthPage 없음으로 기존 로그인 복원을 확인했다. 데이터 비교를 위해 정지한 뒤 일반 앱을 다시 열었다.

실제 사용 명령(이 환경에서는 같은 SDK를 실행하는 work/run_flutter.ps1 래퍼 사용):

```powershell
dart format lib/theme/app_theme.dart lib/features/trips/checklist_widgets.dart lib/features/trips/trip_workspace.dart lib/features/photos/photo_widgets.dart test/blue_white_ui_test.dart test/checklist_design_test.dart test/photo_ui_test.dart
flutter test --no-pub --reporter expanded
flutter analyze --no-pub
flutter test integration_test/return_checklist_test.dart integration_test/inspection_record_test.dart integration_test/photo_input_test.dart --no-pub --no-uninstall --device-id=emulator-5554
flutter run --debug --no-pub --device-id=emulator-5554 --dart-define-from-file=firebase.local.json
```

전체 시험에서 PHOTO_MIGRATION_SNAPSHOT은 기존 보존 v4 파일의 임시 시험 복사본을 가리켰다. 실제 사용자 DB는 시험 저장소로 열지 않았다. SDK 캐시 잠금·Android 도구 접근은 확장 실행으로 수행했다. Firebase 플러그인의 KGP 기존 경고는 UI 변경과 별개이며 소스/의존성을 임의 업그레이드하지 않았다.

## 검토와 중간 실패

읽기 전용 독립 검토에서 P0~P2 지적은 없었다. 권장한 가로 사진 선택 접근 시험을 추가해 통과했다. 이후 실제 Android 합성 화면을 직접 보고 필터 글자가 흰색으로 표시되는 문제를 발견했다. SDK RawChip은 TextStyle 전체의 상태 속성 대신 color의 상태 값을 해석하므로 WidgetStateColor로 고쳤다. 회귀 시험 실패를 확인한 뒤 수정했고 최종 전체116개·분석이 통과했다. 초기 ChipThemeData에 없는 생성자 인자는 컴파일 오류로 확인하고 제거했다. 실패를 데이터 삭제로 우회하지 않았다.

## 실제 데이터 보존·인계

작업 시작 Git 변경과 공유 파일 원본은 Git 제외 work/blue-white/before-sources, preexisting.patch, source-hashes.json에 보존했다. 이 작업의 UI 차이는 해당 원본과 비교하며 다른 작업을 섞어 커밋하지 않았다.

Android 시험 전 실제 앱을 정지하고 DB/사진을 work/blue-white/before에 보존했다. v5·무결성ok·FK 위반0, 여행1·준비물3·기록0·기록항목0·사진참조0·pending0·사진파일0이다. 여섯 테이블의 전체 열/행을 정렬해 계산한 SHA-256:

`6ba1c1822ae3c572b39929be615d45c7c359130e045fbfebf7811f8e24b019bc`

최종 일반 앱 업데이트/초기화/hot reload 후 work/blue-white/after에 수집한 **여섯 테이블의 모든 열/행·버전·무결성·외래 키·사진 파일 목록/바이트가 작업 전과 동일**하다. 위 SHA-256과 행 수도 동일하다. 보존본으로 실제 DB를 덮어쓰지 않았다. 실제 자료의 기록/사진0건을 해당 기능 전체 보존 검증으로 확대하지 않는다. 자료가 있는 경우의 보존은 별도 SQLite/Android 사진·기록 시험에서 검증했다. 보호한 소스의 해시 비교로 저장소·컨트롤러·인증·모델·사진 파일/gateway/coordinator·Android 설정·의존성 및 기존 타 작업 변경을 보존했음을 확인했다.

로그는 work/blue-white/all-tests-final.log, analyze-final.log, android-tests-final.log, app-run-final.log에 있다. 전후 보존본·실제 화면·합성 화면은 Git 제외 work/blue-white 안에만 둔다.

기능 개발 측은 최신 테마·평면 목록·목록 아래 PhotoSection 배치를 유지한다. 기능 로직 변경이나 새 인계용 API는 필요하지 않았다. 사진/직접 체크 구분, UID 경계, 자동 저장·불변 기록 정책은 기존 그대로다. Gemini 실제 인식 시험과 모델/중계 서버/AI 설계는 후속 범위다.

미검증: 실물 기기·실제 TalkBack 읽기/외장 키보드·다양한 Android 버전·카메라/원격 공급자의 이번 재시험. 사진 네이티브 gateway는 기존 구현/검증을 유지했으며 이번에는 모의 gateway와 실제 SQLite/파일·UI 통합으로 확인한다. 커밋·push하지 않았다.
