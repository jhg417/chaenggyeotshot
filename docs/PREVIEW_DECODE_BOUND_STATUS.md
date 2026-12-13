# 세로 사진 미리보기 디코딩 긴 변 제한

2026-11-08 · PROJECT_CONTEXT1.38 / BR-032 / AC-047·050·074·092 / 기준3371a0b

변경사항:
- 묶음 사진 미리보기·편집·확대에서 폭/높이를 함께 계산해 디코딩 긴 변을2048px 이하로 제한했다.
- 카드512px·선택/근거 사진256px도 같은 비율 계산을 사용하며 작은 원본은 확대하지 않는다.
- 다시 읽기는 실제 표시와 같은 치수의 이미지 캐시 키를 비워 재시도한다.
- UI 배치/비율·원본·분석1024px·SQLite v10·두 체크/사진/점검 기록을 유지했다.
- 합성 사진의 실제 디코딩과 관련28개 시험·정적 분석·빌드/에뮬레이터 보존 업데이트를 확인했다. 실제 AI 호출0회다.

제안: 추가 기능/패키지/정책 제안은 없다. 실물 메모리 프로파일과 다른 사진 품질 시험은 이번 범위에서 수행하지 않았다.

## 원인과 수정 범위

`lib/features/bundles/bundle_widgets.dart`에서 `Image.file`에 `cacheWidth`만 지정해 세로 길이를 제한하지 못했다. 원본3000×4000은 기존에 실제2048×2730으로 디코딩됐다. 화면의 높이320 제한이나 `BoxFit.contain`은 표시 크기이며, 이 디코딩 메모리를 줄이지 않는다.

작은 private `_decodeSize`로 원본 비율·최대 긴 변을 기준으로 두 정수 치수를 계산하고 `cacheWidth`/`cacheHeight`를 함께 지정한다. 미리보기/확대2048, 작은 카드512, 번호 선택/구형 근거 사진256을 유지한다. 기존 `PhotoPreviewPage`와 기록 사진은 이미 양쪽 치수를 계산해 제한하므로 수정하지 않았다. 사진 파일·저장소/컨트롤러·AI 이미지 변환은 바꾸지 않았다.

묶음의 확대/미리보기 실패 재시도에도 같은 계산을 적용했다. 기존 fullSize 재시도에서512px 폭 캐시를 비우던 불일치도 실제2048px 경로의 두 치수로 맞췄다. 저장·취소·사진 순서·분석 요청/체크 정책에는 관여하지 않는다.

## 실제 디코딩 확인

합성 PNG를 실제 파일 저장/사진 가져오기 경로에 넣고, 위젯이 받은 `RawImage.image`의 픽셀 크기를 확인했다. 계산 함수의 반환값이나 ImageProvider 설정만 확인한 시험이 아니다. 실제 사용자 사진은 fixture로 쓰거나 모델에 보내지 않았다.

| 원본 | 수정 후 실제 디코딩 | 확인 |
|---|---|---|
| 세로3000×4000 |1536×2048|대표 사진·편집창·확대 모두 긴 변2048 이하|
| 가로4000×3000 |2048×1536|가로 비율 유지|
| 작은640×480 |640×480|원본보다 확대하지 않음|

첫 세로 예의 디코딩 픽셀 수는5,591,040에서3,145,728로 약43.7% 줄었다. 이는 해당 크기의 디코딩 픽셀 비교이며 앱 전체 RAM/RSS·GPU 메모리를 실측한 감소율은 아니다. 실제 크래시/OOM이나 모든 기기의 성능 개선 수치를 주장하지 않는다.

## 실제 수행 검증

| 항목 | 명령·결과 |
|---|---|
| 실패 재현 | runner `test --no-pub --concurrency=1 --timeout=60s --reporter=expanded test/bundle_photo_preview_test.dart`: 갤러리/편집2개가 기대1536×2048·실제2048×2730으로 실패, 기존3개 통과 |
| 관련 회귀 | 같은 runner/옵션으로 `bundle_photo_preview_test.dart`, `analysis_image_test.dart`, `analysis_activity_widgets_test.dart`, `photo_ui_test.dart`, `bundle_workspace_test.dart`, `open_workspace_test.dart`, `record_evidence_ui_test.dart`, `bundle_record_ui_test.dart`, `open_record_ui_test.dart`: **28개 통과**, 약54초 |
| 포맷·정적 분석 | 변경 Dart2개 `dart format`, runner `analyze --no-pub`: **No issues found**, 3.5초 |
| 빌드 | `./work/multi-photo-implementation/run_flutter_locked.ps1 build apk --debug --no-pub --target-platform android-x64 --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false`: **성공**, 12.7초. 기존 KGP 이행 안내 유지 |
| 서명/업데이트 | 기존 Android debug 서명 일치 확인 후 직접 `adb -s emulator-5554 install -r --user 0`: **Success**. 실패 제거 fallback·앱 제거·데이터 초기화 없음 |
| 실행 | 일반 앱 실행·미처리/레이아웃/Fatal 오류0건·자동 생성 시작0건. 분석 버튼·전송 확인 미조작 |
| 독립 검토 | 읽기 전용 재검토에서2048/512/256·비확대·표시/재시도 캐시 키 일치, UI/원본/분석/저장 경계의 차단 사유 없음 |

작은 화면/글자2배·키보드에서 사진3장의 전체 표시·취소/저장 접근을 유지했고, 합성 원본 바이트·선택 후 ID/사진 순서/확정 맥락·편집 취소 상태가 유지됨을 확인했다. 출발/복귀 직접 체크·스캔의 비차단/정지·기록 조회/독립 사진·누락 안내와 분석1024px 기본값도 관련 회귀에 포함했다. 호스트 시험은 별도 DB·합성 파일·모의 gateway만 사용한다. 전체 호스트 시험·Android 자동 통합 시험은 이번 제한된 변경에 맞춰 반복하지 않았다.

## 기존 자료와 실행 상태

기존 승인 범위의 DB·앱 전용 사진만 Git 제외 PC 로컬 보존본에 복사하고 기기↔PC 해시·무결성/FK를 확인했다. 업데이트 후 **SQLite v10 기존31테이블의 전체 값/ID/UID·DDL/인덱스·시퀀스와 사진5개의 바이트가 동일**했다. 두 체크·복귀 대상/전용·현재/기록 사진·원래/수정 판정·불변 점검 기록을 유지했고 마이그레이션·자동 복원·앱 제거는 하지 않았다.

제품 구현 변경은 `bundle_widgets.dart` 한 파일이고 관련 시험은 `bundle_photo_preview_test.dart`다. 저장·인증·모델/프롬프트·분석용1024px·원본/기록 사진 파일 처리·설정·의존성의 작업 전 해시를 보존했다. 문서는 PROJECT_CONTEXT/AGENTS의 확인 기준과 [기존 발견 이력](FIREBASE_GUIDE_REFRESH_STATUS.md)의 후속 상태를 갱신했다.

일반 AI 활성 앱을 에뮬레이터에 반영해 실행했지만 실제 AI 호출은0회다. 실물 폰 업데이트·실제 사진 품질 시험·추가 분석·원본 축소/재저장은 수행하지 않았다. 원자료/명령 로그·범위 감사·보존본/비교·APK는 Git 제외 `work/preview-decode-2048-2026-11-08/`에 있다. APK는 `chaenggyeotshot-preview-bounded-ai-enabled-emulator-debug.apk`, SHA-256 `3c22fb7ff69a323681a62c7af9cf0dcea49413c825be17ae4cc6dcd12e121650`이다. x86_64 에뮬레이터용이며 실물 배포본은 아니다. 커밋·푸시는 하지 않았다.
