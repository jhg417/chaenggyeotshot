# Firebase 연결 안내 정리와 커밋 전 검토

2026-11-08 · PROJECT_CONTEXT1.37 / AGENTS.md · 기존 작업 기준515a4b1

변경사항:
- Firebase 안내와 README의 현재 연결 설명을 자유 품목/schema3·사진1~3장·최대20후보/20대상·1024px에 맞췄다.
- 사진/AI 독립 기록, 직접 체크 분리, 실제 준비/대기/저장 표시와 제한을 반영했다.
- 기존 Firebase 클라이언트 설정·AI 활성 옵션과 데이터 보존 설치 경로를 구분했다.
- 이전 버전/시험 이력은 남겼으며 기존 승인 UI·진단·기본값 작업을 로컬 커밋 대상으로 검토했다.

제안:
- 세로 사진 미리보기의 디코딩 메모리 개선을 후속 작업으로 남긴다. 이번에는 요청대로 제품 코드를 유지한다.
- 실제 Firebase 콘솔 강제/차단·모니터링·release 배포 설정과 실물 최신 전체 점검은 별도 확인한다.
- 사진 품질 시험과 추가 AI 호출은 계속 보류한다.

## 문서와 실제 코드 대조

`docs/FIREBASE_AI_SETUP.md`와 README의 현재 안내를 `bootstrap.dart`, `FirebaseAnalysisGateway`, 자유 품목의 외부 전송 확인 UI/모델, 현재 이미지 변환·기록 및 Android 설정과 대조했다. 기존6종/단일 사진·사진 없는 기록 설명은 도입 이력으로 구분했고, 새 요청의 현재 제한으로 안내하지 않는다. 사용자 확인 대조 이름/힌트와 직접 체크/개인 메모의 전송 경계도 구분했다.

Firebase 공식 [시작 안내](https://firebase.google.com/docs/ai-logic/get-started?platform=flutter), [인증 사용자 모드](https://firebase.google.com/docs/ai-logic/auth-mode), [App Check](https://firebase.google.com/docs/ai-logic/app-check), [모니터링](https://firebase.google.com/docs/ai-logic/monitoring)을 읽기 전용으로 확인해 안내 링크와 설정 경로를 점검했다. 실제 프로젝트 콘솔 상태를 확인·변경하거나 공식 설명을 해당 프로젝트의 검증 완료로 표시하지 않았다.

## 실제 수행 검증

| 항목 | 실행·결과 |
|---|---|
| 전체 호스트 시험 | `./work/multi-photo-implementation/run_flutter_locked.ps1 test --no-pub --concurrency=1 --timeout=60s --reporter=expanded`: **504개 통과 / 조건부1개 제외**, 약3분37초. 제외는 `test/photo_repository_test.dart`의 외부 v4 보존본 경로 `PHOTO_MIGRATION_SNAPSHOT` 미지정 조건 |
| 정적 분석 | 같은 runner `analyze --no-pub`: **No issues found**, 10.3초 |
| 포맷 | SDK `dart format --output=none --set-exit-if-changed`를 커밋 대상 Dart23개에 적용: **0개 변경** |
| 문서 | 로컬 링크·현재/과거 표현·실제 UI 버튼·기본 모델/해상도·전송/저장/설치 경계를 대조. `git diff --check` 통과 |
| 제품 보존 | 작업 시작 시 기존277파일 해시 저장·비교. 이 작업에서 수정한 기존 파일은 **README.md와 docs/FIREBASE_AI_SETUP.md 두 문서뿐**이며, 별도로 이 보고서 추가. 기존 코드·설정·시험·다른 미커밋 변경은 그대로 유지 |
| 실행 경계 | 실제 기기/업무 DB·원본 사진 접근·앱 빌드/설치/제거·Firebase 설정 변경·메일 발송·사진 품질 시험·실제 AI 호출을 하지 않음. 호스트 시험은 별도 시험 DB/합성 사진/모의 gateway 사용 |

이번에는 문서만 바꿨으므로 APK를 다시 빌드하거나 Android 통합 시험을 실행하지 않았다. 직전 일반 APK·실제31테이블/사진5개 보존 검증은 [1024px 적용 보고](ANALYSIS_1024_DEFAULT_STATUS.md)의 해당 시점 결과이며 이번에 재측정한 것으로 세지 않는다.

## 커밋 대상과 비밀 정보 확인

기존 승인 작업의 앱 소스·시험·설계/검토/검증 문서와 이번 안내를 명시 목록으로 검토한다. `.agents/` 로컬 스킬172파일, Git 제외 `work/`의 APK/로그/실사진/DB 보존본, `firebase.local.json`·모든 위치의 `google-services.json`은 포함하지 않는다. Git ignore 적용과 스테이지 목록을 별도로 확인한다. 다른 채팅의 변경을 새로 만든 것으로 설명하거나 임의로 고쳐 합치지 않았다.

검토한 텍스트에는 API 키 패턴, 서비스 계정/PEM 개인 키, GitHub/AWS 토큰, JWT, App Check 개발 비밀, 자격 증명 포함 URL·비밀 환경 변수 대입을 검사하고 문서·소스 변경을 수동 검토했다. 검사 범위의 비밀 값과 금지된 로컬 산출물은 탐지되지 않았다. 실제 설정 값·토큰을 읽어 출력하거나 로컬 자격 증명을 검색 자료로 보내지 않았다. 해시/프로젝트명/패키지명·합성 시험 문자열은 비밀 키와 구분했다. 스테이지에서도 같은 검사를 반복한 뒤 로컬 커밋하며 푸시는 이번 범위가 아니다.

목록·소스 해시·검사 결과·명령 로그는 Git 제외 `work/firebase-docs-commit-2026-11-08/`에 둔다. 고정 패턴 검사와 수동 검토의 범위이며 모든 종류의 비밀 부재를 수학적으로 보장하는 검사는 아니다.

## 읽기 전용 검토에서 남긴 항목

> 2026-11-08 후속 사용자 승인으로 아래 미리보기 디코딩 문제를 보완했다. [수정·실제 검증](PREVIEW_DECODE_BOUND_STATUS.md)을 참조한다. 아래 내용은 커밋3371a0b 당시 발견/미수정 상태의 이력으로 보존한다.

커밋 전 별도 코드 검토에서 **P2: 세로 사진 미리보기 디코딩 메모리**를 확인했다. `lib/features/bundles/bundle_widgets.dart`의 fullSize 경로는 `cacheWidth: 2048`만 지정해 높이를 제한하지 않는다. 예를 들어3000×4000 원본은 약2048×2730으로 디코딩될 수 있어 문서의 미리보기 긴 변2048px보다 크다. 편집창은 사진3개를 함께 만들기 때문에 디코딩 메모리도 커질 수 있다. 이는 코드/크기 기반 계산이며 실물 OOM이나 크래시를 관찰한 결과가 아니다.

이번 요청은 기존 제품 코드를 유지하는 커밋 점검이므로 수정하지 않았다. 다음 개선에서는 원본 비율로 두 디코딩 치수를 계산해 미리보기 긴 변을 제한하고, 원본 사진·확대/표시 비율·분석1024px·DB/체크/기록을 보존하는 검증이 필요하다. 계정/취소 경계와 새 진단 로그에서는 이 검토 범위의 보안 차단 사유를 발견하지 못했으며, 이를 전체 서비스 보안 검증 완료로 확대하지 않는다.
