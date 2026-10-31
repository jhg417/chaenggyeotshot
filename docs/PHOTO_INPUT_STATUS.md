# 사진 입력 구현·검증

2026-10-30. 사용자 승인: 사진 입력 설계 PH-01~06, FR-010~012·022, BR-032, AC-045~050.

2026-10-31의 삼성 JPEG 메타데이터 호환 오류 수정은 문서 끝의 추가 검증을 참조한다. 아래 최초 구현 기록의 테마/DB/시험 수는 당시 기준이며 최신 블루·화이트·SQLite v6·AI 구현은 docs/AI_ANALYSIS_STATUS.md를 함께 따른다.

## 구현

- 여행 상세의 출발/복귀 사진 카드에서 사진 촬영·기기 선택·미리보기·확대·사용/취소·교체를 제공한다. 현재 청록색 테마·기존 체크 위젯·필터·하단 동작을 유지한다.
- ‘이 사진 사용’에서만 앱 전용 복사본과 SQLite 사진 참조를 확정한다. 이전/다른 단계 사진은 새 저장 성공 전까지 보존한다. 원본을 삭제하지 않는다. 추가 시각은 원본 촬영 시각과 구분한다.
- 사진 바이트는 app_flutter/photos, 메타데이터는 기존 연결의 SQLite v5에 둔다. v4의 네 테이블은 그대로 두고 stage_photos/pending_photo_request만 추가한다.
- JPEG/PNG/정지 WebP, 0초과~20MiB·50MP 이하로 검증한다. 실제 형식·정지 프레임·치수·디코딩 가능 여부를 검사하며 미리보기 긴 변2048px, 카드512px로 제한한다.
- PhotoCoordinator가 단일 외부 요청, UID/여행/단계/토큰/이전 사진 확인과 게시·DB 확정·정리를 관리한다. 선택/파일 가져오기 동안 DB 트랜잭션을 유지하지 않는다.
- 앱 시작 시 lost data는 한 번 회수한다. 같은 UID·유효 여행/단계·이전 사진·24시간 이내 pending만 복구 후보로 제안하며 자동 확정하지 않는다. 계정 변경·취소·늦은 응답은 새 상태를 덮지 않는다.
- 사진 실패·누락·손상은 별도 오류와 재선택으로 처리한다. 수동 점검과 기록을 유지한다. 취소 직후 수동 체크/이탈을 다시 허용한다.
- 사진 폴더만 Android 구형/신형 클라우드 백업·기기 이전에서 제외한다. 기존 DB/인증 설정을 전체 제외하지 않는다.
- 수동 점검 기록은 기존 불변 복사본으로 유지하며 사진을 포함하지 않는다. AI 요청·가짜 판정·자동 체크는 추가하지 않았다.

## 검증

- 변경 전 기준78개 통과. 최종 기존/신규 단위·화면 **112개 통과**, 실제 보존 v4 DB의 임시 복사본 마이그레이션 시험 포함.
- 파일12개, SQLite13개, coordinator8개, UI1개를 추가했다. 정상 형식·경계값·원본 유지·보호 파일 정리·신규/기존 버전/부분 DDL 롤백·CAS·계정·지연·취소·저장 실패 후 재시도를 검증했다.
- 화면 시험은320×640·글자2배에서 사진 선택·미리보기 스크롤·취소와 체크 보존을 실제 조작한다. 네이티브 파일 작업 완료를 기다리고 지연 생성된 버튼까지 스크롤한다.
- 최종 정적 분석: 문제 없음.
- Pixel_9_Pro Android API37에서 사진 저장/기존 네 테이블 보존/교체/취소/재연결·화면1개, 기존 복귀2개·기록2개, 실제 시스템 카메라 촬영·JPEG 검증·사진 선택기 취소1개를 각각 통과했다(**총6개**). native gateway 시험은 운영자 ADB 조작을 병행한 opt-in 시험이며 기존 실제 사용자 DB를 사용하지 않는다.

## 보존·검토

실제 앱 DB를 변경 전 work/photo-input/before에 보존했다. SQLite v4, 무결성ok, 외래 키 위반0. 여행1·준비물3·기록0·기록 항목0이며 네 테이블 전체 값 비교 SHA-256은 다음과 같다.

`ca9769515df8a18f455d9bb17214158f02d76aa00da3cfb47e86d699f53fc93f`

일반 debug APK 빌드·데이터 유지 업데이트·실행, 공식 Flutter MCP hot restart 성공과 runtime errors 없음, 위젯 트리의 TripWorkspace/기존 로그인 복원을 확인했다. 업데이트 후 보존본은 SQLite v5·무결성ok·외래 키 위반0이며 위 네 테이블의 행 수와 SHA-256이 **변경 전과 동일**하다. 비교를 위해 앱을 정지한 뒤 다시 일반 앱을 실행했다. 실제 DB를 보존본으로 덮어쓰지 않았다.

기록이 없는 실제 자료의 비교를 기록 보존 시험으로 확대하지 않는다. 기록이 있는 SQLite/Android 별도 시험에서 두 단계 기록·현재 속성·두 체크·대상·전용 값의 불변을 검증한다. 보존본·로그·합성 시험 화면은 Git 제외 work/에만 둔다.

독립된 읽기 전용 검토에서 취소된 느린 가져오기의 수동 점검 잠금과 세로 이미지의 카드 디코딩 크기 문제를 지적받았다. 취소 회귀 시험의 실패를 먼저 확인하고 수정했으며 두 지적의 재검토에서 추가 P0~P2 문제는 없었다. 검토자는 시험을 실행하지 않았다.

## 실제 실행과 한계

실행 로그: work/photo-all-tests.log, work/photo-android-final.log(사진1·기록2 성공), work/photo-return-final.log(최종 복귀2 성공), work/photo-native-final.log(실제 카메라/선택기1 성공). 초기 실행의 실패는 아래와 같이 보완했고 최종 각 시험은 통과했다. Android 시험은 별도 DB/사진 폴더와 --no-uninstall을 사용한다. 기존 자료 초기화·앱 제거·실제 DB 덮어쓰기는 하지 않는다. 기존 스크립트는 네이티브 저장 완료 전 추가/닫기 버튼을 누르거나 아직 생성되지 않은 행에 접근했다. 실제 버튼 활성·입력창 종료를 기다리고 필요한 곳까지 스크롤하도록 시험을 보완했다. 제품 저장 정책을 지연 시간으로 우회하지 않았다.

```powershell
flutter test --no-pub --reporter expanded
flutter analyze --no-pub
flutter test integration_test/photo_input_test.dart integration_test/inspection_record_test.dart --no-pub --no-uninstall --device-id=emulator-5554
flutter test integration_test/return_checklist_test.dart --no-pub --no-uninstall --device-id=emulator-5554
# 운영자: 카메라에서 촬영/완료, 이어 사진 선택기에서 취소
flutter test integration_test/photo_native_picker_test.dart --dart-define=NATIVE_PHOTO_PICKER_TEST=true --no-pub --no-uninstall --device-id=emulator-5554
```

일반 시험에서는 opt-in 카메라 시험을 건너뛰며 자동화·무인 실행에 시스템 입력을 기다리는 시험을 추가하지 않았다. 테스트용 사진과 네이티브 선택기의 원본은 실제 사용자 사진으로 취급하거나 Git에 포함하지 않았다. image_picker/path_provider의 첫 Android 빌드에서 도구가 요구한 SDK Platform35·CMake3.22.1을 준비했다. Firebase KGP 관련 기존 경고는 남았으나 빌드·네이티브 시험은 성공했다.

실물 기기·Android24·실제 저메모리 Activity 종료 후 결과 복구·원격 사진 공급자·사진 OS 백업/이전 자체는 별도 확인 대상이다. 복구·권한/오류 분기 단위 시험을 실제 기기 전체 검증으로 확대하지 않는다. AI/사진을 포함한 기록 확장·일반 손상 복구는 후속 범위다. 커밋·push는 하지 않았다.

## 2026-10-31 삼성 정지 JPEG 메타데이터 오류 수정

- 사용자 제공 KakaoTalk 사진3장은 정상 디코딩되는 단일 JPEG이지만 이미지 EOI 뒤에143바이트의 삼성 SEF 메타데이터가 있었다. 기존 검사에서 EOI를 파일의 마지막으로 강제해 정상 사진을 손상/복수 사진으로 오인했다. 같은 합성 구조1개와 실제 제공 사진3개에서 수정 전 PhotoFailure를 재현했다. 에뮬레이터의 선택기 캐시에서도 정상 디코딩 가능한 SEF JPEG들을 확인했다.
- photo_file_store.dart의 JPEG 검사만 보완했다. 알려진 숫자 메타데이터 Image_UTC_Data/MCC_Data/Camera_Capture_Mode_Info에 한해 SEFH/SEFT·레코드 종류/이름/크기/범위·중복/겹침/누락·숫자 본문을 검사한다. 임의 후행 바이트·잘린 파일·연결 JPEG·MPF/동영상 부가 데이터는 계속 거부한다. AndroidX의 [SEF 구조](https://github.com/androidx/media/blob/release/libraries/extractor/src/main/java/androidx/media3/extractor/mp4/SefReader.java)와 제공 파일의 구조를 대조했다. 일반적인 모든 SEF 확장을 지원한다는 뜻은 아니다.
- 원본과 앱 보관본의 바이트를 변환/삭제하지 않는다. 기존 AI 전송용 PNG 재인코딩은 계속 부가 메타데이터를 제외한다. 새 패키지·SQLite 구조·UID/체크/기록/사진 정책·블루·화이트 UI 변경은 없다.
- 새 영구 회귀2개: 합성 정지 SEF JPEG의 가져오기/보관/재검증/원본 유지, 잘못된 범위/길이/중복·잘림·타입/이름 불일치·동영상·연결 사진 거부. 사용자 사진은 시험 fixture/커밋에 넣지 않았다. 실제 사진을 읽는 임시 재현 시험은 Git 제외 work/photo-jpeg-debug에만 둔다.
- ./work/run_flutter.ps1 test --no-pub:147개 통과·과거 사용자 보존본 경로에 따른 조건부1개 건너뜀. 별도 실제 원본3개 가져오기/보관/AI 파생본 시험도3개 통과했다. 세 번째 사진은 EXIF에 따른 세로 치수2268×4032가 정상이며 재현 시험의 초기 가로 치수 기대값을 정정했다. 원본 파일은 수정하지 않았다.
- ./work/run_flutter.ps1 analyze --no-pub:문제 없음. 별도 AVD5556에서 photo_jpeg_metadata_test.dart/photo_input_test.dart/analysis_test.dart를 --no-uninstall·별도 시험 자료로 실행해 Android3개 통과. 네이티브 JPEG 디코딩·보관 후 재검증·메타데이터 없는 PNG 생성과 기존 사진/AI 경계를 검증했다. 실제 외부 AI 호출은 실행하지 않았다.
- 기존 기기5554는 이전 사용자 허용에 따라 현재 v6 DB/앱 전용 사진을 work/photo-jpeg-debug/device-preservation에 보존·기기/PC 해시 검증 후 adb install -r로 일반 앱을 업데이트했다. 현재 여행1·준비물2·종류 연결1의 업데이트 전후 전체 값, 기존10테이블(android_metadata 포함)·DDL/인덱스·ID sequence가 동일했고 무결성/외래 키 검사도 정상이다. 사진/기록은0인 실제 자료 한계를 가상/native fixture와 구분한다. 이 수량은 사용자가 직접 변경한 최신 상태를 기준으로 하며 앞선3개 원본 시점으로 되돌리지 않았다.
- 기존 AI 활성화 실행 옵션을 유지해 정상 실행했고 관찰한 앱 로그에 미처리 예외/오버플로는 없었다. 기존 기기의 디버거 attach는 VM 연결을 끝내지 못해 중단했으며 이를 hot reload 성공으로 보고하지 않는다. 별도5556 일반 Flutter 실행에서 hot reload는296ms에 성공했다(소스 변경이 추가로 없으므로0라이브러리, reassemble91ms). 앱 제거·DB 초기화·개인 사진 로그/커밋·실제 AI 생성은 하지 않았다.
- 직접 변경한4개 Dart 파일의 포맷 확인은 변경0개, git diff --check 및 보고서 참조/공백 검사 통과. 실제 제공 사진은 로컬 Flutter 디코더/전송 파생본 시험이며, 수정 앱에서 시스템 사진 선택기를 통한 실제 사진 재선택·사용 확정과 Firebase 외부 분석은 사용자 재시도에서 확인할 범위다.
