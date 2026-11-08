# 분석용 이미지 기본 긴 변 1024px 적용

2026-11-08 · 사용자 승인 · PROJECT_CONTEXT1.37 · FR-013 / BR-037 / AC-074

변경사항:
- 추가 해상도 옵션 없이 분석용 PNG 긴 변 최대1024px를 기본으로 적용했다.
- 작은 사진은 확대하지 않고 가로세로 비율·원본·미리보기/UI를 유지한다.
- 기존 모델·프롬프트·40초·SQLite v10/사진/출발·복귀 체크/점검 기록을 유지했다.
- 관련 시험30개·정적 분석·빌드/에뮬레이터 업데이트·실제 자료 보존을 확인했다. 추가 AI 호출은0회다.

제안: 이번 승인 외의 기능·설정 변경은 없다. 다른 사진의 품질 시험은 계속 보류한다.

## 적용 범위

제품 구현 변경은 `lib/features/analysis/analysis_image.dart`의 축소 후보 **`[1536, 1024]` → `[1024]` 한 줄**이다. 기본 `StoredAnalysisImageSource(files).prepare(photo)`가 단일/묶음, 자유 발견/목록 대조의 새 분석 이미지에 공통 적용한다. 새 환경 변수·실행 옵션·패키지·UI 선택기를 추가하지 않았다. 기존 Firebase 연결/AI 활성 설정은 유지한다.

1024px보다 작은 사진은 확대하지 않고, 가로/세로 방향 모두 비율을 유지한다. 원본 검증·20MiB/50MP 입력 제한·분석 PNG 한 장4MiB·총12MiB·직렬화18,000,000bytes 상한과 기존 오류 처리는 유지한다. 1024px PNG가 여전히4MiB를 넘으면 기존 `IMAGE_TOO_LARGE` 오류로 전송을 막는다. 더 작은 해상도·새 포맷으로 임의 변환하지 않는다.

Flash-Lite/MINIMAL·자유 품목 schema3·기존 근거120자 지시·최대 출력6144·40초 요청 제한과 늦은 응답/계정 경계는 그대로다. 이미 저장된 사진·판정·체크·기록은 다시 만들거나 자동 분석하지 않는다. 원본 사진/참조·미리보기2048px·카드512px·블루/화이트 UI·저장/인증 계층은 바꾸지 않았다. 코드 대조에서 직전 승인1024px 시험의 변환과 동일함을 확인했다.

## 실제 수행 검증

| 검증 | 명령·결과 |
|---|---|
| 변경 전 요구 검증 | `run_flutter_locked.ps1 test --no-pub --concurrency=1 --timeout=60s --reporter=expanded test/analysis_image_test.dart`: 새1024px 기대값에 대해 기존1536px 가로/세로2개 실패, 작은 사진1개 통과 |
| 관련 회귀 | 같은 runner/옵션으로 `test/analysis_image_test.dart`, `firebase_analysis_gateway_test.dart`, `open_gateway_test.dart`, `bundle_gateway_test.dart`, `open_coordinator_test.dart`, `open_workspace_test.dart`, `bundle_workspace_test.dart`, `recovery_io_test.dart`: **30개 통과**. 합성 사진·모의 gateway만 사용 |
| 포맷 | SDK `dart format lib/features/analysis/analysis_image.dart test/analysis_image_test.dart`: 두 파일, 추가 포맷 변경0 |
| 정적 분석 | `run_flutter_locked.ps1 analyze --no-pub`: **No issues found**, 3.4초 |
| 빌드 | `run_flutter_locked.ps1 build apk --debug --no-pub --target-platform android-x64 --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false`: **성공**, 13.3초. 기존 KGP 이행 안내는 유지 |
| 서명/설치 | 기존 Android debug 서명 일치 확인 후 `adb -s emulator-5554 install -r --user 0`: **Success**. Flutter run/install의 제거 경로와 실패 시 제거 fallback은 사용하지 않음 |
| 실행 | 일반 앱 실행·시험용 VM 확장 없음·미처리/레이아웃/Fatal 오류0건·자동 생성 시작0건. 분석 버튼·외부 전송 확인은 누르지 않음 |
| 변경 범위 | 작업 전276개 기존 파일 해시 대조: 승인된 구현1개/관련 시험1개/문서5개 외 변경 없음. 별도로 이 보고서를 추가. 기존 gateway/모델/프롬프트·UI/인증/DB/사진/기록 구현은 해시 동일 |

합성 PNG 시험에서는 큰 가로2800×120 →1024×43, 큰 세로120×2800 →43×1024를 확인했다. 작은640×480은 그대로 유지했고, 세 경우 모두 원본 바이트와4MiB 상한·사진 누락 시 기존 오류 대응을 확인했다. 실제 사용자 사진을 테스트 fixture로 추가하지 않았다. 전체 호스트 시험·Android 통합 시험은 이번 한 줄의 변환 변경 범위에 맞춰 반복하지 않았다.

## 기존 자료 보존과 실행 상태

기존 사용자 승인 범위의 DB와 앱 전용 사진만 Git 제외 로컬 폴더에 보존하고, 기기↔PC 해시·DB 무결성/FK를 확인했다. 업데이트 후 **SQLite v10의31개 테이블 전체 값·ID/UID·DDL/인덱스·시퀀스와 사진5개 바이트가 동일**했다. 준비물·출발/복귀 직접 체크·복귀 대상/전용·현재/기록 사진·원래/수정 판정·점검 기록은 보존됐다. DB 마이그레이션·앱 제거·초기화·자동 복원·인증 설정 변경은 하지 않았다.

AI 활성 일반 앱을 에뮬레이터에서 다시 실행했다. 이번 기본값 적용의 실제 AI 호출은 **0회**다. 실물 폰 업데이트·추가 실사진 인식·속도 재측정은 수행하지 않았다.

임시 검증 로그·APK·소스 대조·보존본/비교는 `work/analysis-1024-default-2026-11-08/`에 둔다. APK는 `chaenggyeotshot-1024-ai-enabled-emulator-debug.apk`, SHA-256은 `163ec20dcacfae481a88c93b41d5f3b5bdcfdcec521e7c9c5d49e456cdc47e73`이다. x86_64 에뮬레이터용이며 실물 폰 배포본으로 해석하지 않는다. 커밋/푸시는 하지 않았다.

## 이전 시험과 남은 한계

[직전 실제 비교](OPEN_RESOLUTION_1024_TRIAL_STATUS.md)의 준비 포함 평균40.834→25.255초는 당시6회 측정이며 이번에 다시 측정한 속도가 아니다. 1024px에서 케이블을 별도 후보로 만들지 않은 점과 칫솔 색 오류, 1536px에서도 발생한 후보 묶음/근거 오류를 보존한다. 이번 기본값 승인·시험 통과가 일반 인식 품질 동일·항상25초·비용 절감·시간 초과 완전 해결을 뜻하지 않는다.

과거1536px 도입과2048/1536px 비교는 [도입 이력](ANALYSIS_IMAGE_DEFAULT_STATUS.md), [과거 비교](RESOLUTION_TRIAL_STATUS.md)에 그대로 보존했다. 다른 사진/촬영 환경의 품질 시험은 계속 보류한다.
