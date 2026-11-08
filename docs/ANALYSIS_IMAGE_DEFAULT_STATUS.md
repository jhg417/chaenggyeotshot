# 분석용 이미지 기본 긴 변1536px 적용

> 2026-11-08 후속 사용자 승인으로 현재 기본 긴 변은 **1024px**다. [최신 적용·검증](ANALYSIS_1024_DEFAULT_STATUS.md)을 따른다. 아래1536px와 당시 검증 수치는2026-11-01 도입 이력으로 보존한다.

2026-11-01 · 사용자 승인 기본값 전환 · PROJECT_CONTEXT1.28 · BR-037 / AC-074

변경사항:
- `StoredAnalysisImageSource.prepare`의 축소 후보를1536→1024px로 바꿨다. 해상도용 추가 실행 옵션은 없고 단일/묶음·출발/복귀의 새 분석 요청에 공통 적용한다.
- 작은 사진은 확대하지 않으며 PNG 한 장4MiB 제한·기존 오류 처리를 유지한다. 이전 저장된 사진/분석/체크/기록은 다시 쓰거나 자동 분석하지 않는다.
- 모델·기존 근거 지시·원본·미리보기/UI·SQLite v9는 유지했고 일반 앱을 데이터 보존 업데이트했다.

제안: 새 기술/정책 제안 없음. 다양한 사진·실물 휴대전화·장기간 속도/비용 평가는 남긴다.

## 코드와 유지 범위

제품 변경은 [analysis_image.dart](../lib/features/analysis/analysis_image.dart)의 `[2048,1536,1024]` → `[1536,1024]` 한 곳이다. 새 환경 변수·실행 플래그·패키지·UI 선택기는 추가하지 않았다. 기본 호출 `StoredAnalysisImageSource(files).prepare(photo)` 자체가1536px 상한을 사용한다. 기존 Firebase/ENABLE_FIREBASE_AI 설정은 유지하며 별도 해상도 옵션은 필요 없다.

가로/세로 모두 비율을 유지해 긴 변을 최대1536px로 만들고 작은 사진은 원래 크기를 유지한다. PNG가4MiB를 넘으면1024px를 시도한다. 입력 검증과 원본20MiB/50MP 제한, 묶음12MiB/직렬화18,000,000bytes 제한은 변경하지 않았다. 원본 보관 파일과 미리보기2048px·카드512px, 사진 참조/시간/ID/UID·UI는 그대로다.

`analysis_models.dart`와 `firebase_analysis_gateway.dart`는 작업 전후 바이트가 같다. Flash-Lite/MINIMAL·원래 근거120자 상한 지시·출력6144·3장/6종·40초·엄격 parser·기록/독립 직접 체크 정책을 유지했다.1536px 제품 코드는 import/클래스명 정규화 후 [성공한 시험](RESOLUTION_TRIAL_STATUS.md)의 변환 코드와 정확히 같았다.

[analysis_image_test.dart](../test/analysis_image_test.dart)는 큰 가로/세로와 작은 사진3조건으로 확장했다. 새 패키지나 fixture 사진 없이 합성 PNG로 기본 크기·비확대·원본 바이트/읽기 실패 경계를 검증한다. 기준 문서와 승인 여러 장 설계에 현재 기본값을 반영하되 과거2048px 시험/속도 이력은 덮어쓰지 않았다.

## 실제 수행 검증

| 대상 | 실제 명령·결과 |
|---|---|
| 변경 전 회귀 | SDK runner의 `test --no-pub --concurrency=1 --timeout=60s --reporter=expanded test/analysis_image_test.dart`: 큰 가로/세로2개가 기대1536/실제2048로 실패, 작은 사진1개 통과 |
| 관련 회귀 | `./work/multi-photo-implementation/run_flutter_locked.ps1 test --no-pub --concurrency=1 --timeout=60s --reporter=expanded test/analysis_image_test.dart test/firebase_analysis_gateway_test.dart test/bundle_gateway_test.dart test/analysis_coordinator_test.dart test/bundle_coordinator_test.dart test/photo_file_store_test.dart test/bundle_workspace_test.dart`: **46개 통과**. 기본 크기/원본 보존·모델/요청 경계·분석/취소/계정·묶음 편집/수량 확인/출발 생성→복귀 직접 체크 포함 |
| 포맷/정적 분석 | SDK `dart format lib/features/analysis/analysis_image.dart test/analysis_image_test.dart`:0변경. 같은 runner의 `analyze --no-pub`: **No issues found** |
| Android 일반 빌드 | 같은 runner의 `build apk --debug --no-pub --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true`: 성공. 해상도 플래그 없음, 기존 KGP 이행 안내 유지 |
| 실제 업데이트/실행 | emulator-5554에 `adb install -r`로 성공, 일반 main 정상 실행·hot reload461ms/0라이브러리·여행 홈 확인. CLI attach 재연결 안내는 있었으나 독립 VM/UI 검사에서 시험 확장 부재·미처리 예외/레이아웃 오류 미관찰 확인 후 연결만 종료 |
| 실제 자료 보존 | 기존 승인 범위 DB/app_flutter/photos만 Git 제외 work/resolution-default/device-preservation/before·after1에 보존. `device_verify.py snapshot/compare`: **23테이블 전체 값/열·ID/UID·두 체크/대상/전용·사진/분석/기록 참조·스키마/인덱스/ID 시퀀스 동일**, **사진5파일 바이트 동일**, 기기↔PC SHA-256·무결성/FK 정상 |
| 다른 작업 보존 | 작업 전152개 제품/시험/Android 파일 중 변경은 위 Dart2파일뿐. UI·모델·기존 근거·저장/인증·의존성/Android 설정을 유지하고 이전 미커밋 변경을 보존. 커밋·푸시하지 않음 |

원래 앱 제거·DB 초기화·사진 삭제·시험 APK 설치·실제 여행의 사진 확정/분석/직접 체크/기록 저장은 하지 않았다. 업데이트/핫 리로드 후 자료를 비교하고 일반 앱을 다시 켜두었다. 인증 preferences/토큰·전체 AVD는 보존본으로 복사하지 않았다. 로그와 비교 요약은 Git 제외 `work/resolution-default/`에 둔다.

## 미검증과 이전 측정의 구분

이번 기본값 적용에서 추가 외부 모델 호출은 **0회**다. 실사진3장1536px 평균14.421초/매회18/18·묶음6/6은 직전 승인 비교 시험 결과이며 이번에 속도를 재측정한 값이 아니다. 다양한 사진 정확도·실물 휴대전화·P95·최대 메모리·실제 비용은 미검증이다.

변경 범위에 맞춰 관련46개·정적 분석·일반 APK/기기 실행·실제 자료 보존을 확인했다. 전체 호스트 회귀와 새 Android 통합 시험은 재실행하지 않았다. 이전 Android/실사진 시험을 이번 새 실행 횟수로 세지 않으며, SQLite 구조·기존 데이터에는 마이그레이션이 필요하지 않았다.
