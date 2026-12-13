# 휴대전화·에뮬레이터 동일 앱 설치 및 AI 인증 준비

2026-11-09 · PROJECT_CONTEXT1.39 / AGENTS.md

변경사항:
1. 현재 UI/기능에 AI를 활성화한 ARM64/x86_64 공용 개발용 APK를 만들었다.
2. 갤럭시 SM-N981N과 Pixel 에뮬레이터에 동일 APK를 제거 없이 업데이트했다.
3. 사용자 명시적 허용 후 휴대전화 App Check 디버그 토큰을 Firebase에 등록했다.
4. 두 기기의 기존 자료를 각각 유지했고 기기 간 DB/사진을 옮기지 않았다.
5. 코드/기존 설정/기존 문서는 변경하지 않았으며 실제 AI 생성·사진 품질 시험은0회다.

제안: 추가 기능/정책 제안은 없다. 실제 사진 분석은 사용자가 앱에서 명시적으로 실행할 수 있다.

## 설치 파일과 같은 설정

APK: `work/mobile-ai-install-2026-11-09/chaenggyeotshot-ai-android.apk` (165,164,047바이트).

SHA256: `e4083fe44a1c053b8ee6d66ecfaedf55ff19125febd4e2a9cb4efa523b2a190b`.

두 기기의 실제 설치된 `base.apk` SHA256이 이 값과 같음을 확인했다. 기존 앱과 동일한 debug signer도 확인했다. `lib/arm64-v8a/libflutter.so`와 `lib/x86_64/libflutter.so`를 함께 포함한다. CPU별 빌드 산출물의 차이를 피하기 위해 공용 APK를 두 기기에 모두 적용했다. 화면 크기/OS에 따른 배치는 Flutter의 기존 반응형 동작을 따른다.

실제 빌드 명령:

```powershell
./work/multi-photo-implementation/run_flutter_locked.ps1 build apk --debug --no-pub '--target-platform=android-arm64,android-x64' --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false
```

성공55.9초. PowerShell에서 쉼표 인수는 위처럼 한 문자열로 전달해야 한다. 기존 KGP/SDK XML 버전 안내는 남아 있다. 소스/SDK 설정은 바꾸지 않았다.

UI 간소화·블루/화이트·자유 품목/사진1~3장·Flash-Lite/MINIMAL·분석1024px/미리보기2048px·SQLite v10/schema3/기록format3과 기존 수동/체크/기록 동작을 그대로 포함한다. AI 활성·실제 Firebase 설정이 APK에 반영돼 앱 실행 시 별도 개발 옵션이 필요하지 않다.

## 설치·자료 보존 확인

사용자 선택은 ‘앱·AI 설정만 일치, 휴대전화 자료 유지’다. 각 기기의 Android user0·설치/CPU·기존 서명을 먼저 확인했다. 허용된 DB/관련 저널·앱 전용 사진만 로컬 Git 제외 폴더에 보존했고 기기/PC 해시와 DB integrity/foreign key를 확인했다. 인증 저장소는 복사하지 않았다.

설치는 직접 `adb -s <확인한 기기> install -r --user 0 <검증 APK>`만 사용했다. 휴대전화는 USB 스트리밍 설치 종료 코드255가 있어 `--no-streaming -r`도 시도했다. 이 명령도 연결 중단 표시가 있었으므로 성공으로 추정하지 않고 실제 설치 APK의 해시가 새 APK와 일치하는지 확인했다. 에뮬레이터 명령은 Success였다. 앱 제거/초기화/자동 복원·Flutter 설치 fallback은 사용하지 않았다.

| 대상 | 업데이트·인증 준비 후 최종 비교 |
|---|---|
| 휴대전화 SM-N981N / Android13 / ARM64 | SQLite v10 원래31테이블의 전체 값·DDL/인덱스·시퀀스 동일, 사진1개 바이트 동일·새 테이블0. 일반 앱 정상 시작 |
| Pixel 에뮬레이터 / x86_64 | SQLite v10 원래31테이블의 전체 값·DDL/인덱스·시퀀스 동일, 사진5개 바이트 동일·새 테이블0. 일반 앱 정상 시작 |

각 기기의 여행/준비물 ID·UID·속성·두 체크·복귀 대상/전용·사진 참조·점검 기록 전체 행이 이 비교에 포함된다. 실제 자료의 CRUD/체크/분석/기록 저장·삭제는 하지 않았다. 최종 프로세스 로그의 실행 오류0/AI 생성 시작0을 확인하고 앱을 재실행했다. 임시 디버거에 연결을 시도했으나 hot reload/restart는 하지 않았다.

## Firebase 인증 등록·검증

기존 Firebase 프로젝트 `chaenggyeotshot`의 같은 Android 앱을 유지했다. 사용자가 새 기기 허용을 명시적으로 승인한 뒤 **SM-N981N 모바일 2026-11-09** 이름으로 App Check 디버그 토큰을 등록했다. 기존 ‘내 PC Pixel 에뮬레이터’ 등록은 유지했다. Play Integrity/강제 적용/Authentication/결제·모니터링 설정은 변경하지 않았다.

Firebase 콘솔에서 두 등록 이름과 가려진 값을 확인했다. 기기 앱 UID의 로그에서 필요한 디버그 토큰 하나만 선택했으며 토큰은 출력·소스/문서에 기록하지 않았다. 등록에 사용한 비공개 임시 파일은 즉시 삭제했다.

공식 Firebase App Check `exchangeDebugToken`에1회 인증 요청을 보내 새 등록이 유효한 App Check 토큰을 발급함을 확인했다. 값은 메모리에서만 처리하고 저장/출력하지 않았다. 이 검증은 PC에서 공식 인증 API에 보낸 것이며 실제 휴대전화의 사진 분석 성공/인식 품질 시험을 대신하지 않는다. USB 연결 불안정으로 SDK/VM 진단은 완전한 결과를 확보하지 못했다. 실제 AI 생성/사진·DB 전송은0회다.

근거: [Firebase Flutter 개발 기기 등록](https://firebase.google.com/docs/app-check/flutter/debug-provider), [공식 App Check 인증 교환 API](https://firebase.google.com/docs/reference/appcheck/rest/v1/projects.apps/exchangeDebugToken).

## 증거와 남은 범위

빌드/서명·APK manifest·기기별 before/after1/after2 보존본·비교 결과·공식 인증 유효성 결과·가려진 콘솔 증거 화면은 `work/mobile-ai-install-2026-11-09/`에 분리했다. 등록 증거는 `app-check-registration-complete.png`이며 비밀 값은 가려져 있다. 작업 전 소스 지문과 비교해 기록 대상의 기존 프로젝트 파일(.agents/·work/ 등 제외)은 동일하다. 이 보고서만 새 문서이며 커밋/푸시는 하지 않았다.

코드 변경이 없어 호스트 시험/정적 분석은 재실행하지 않았다. 앞선513개/조건부1개 시험은 당시 UI 변경의 검증이며 이번 인증·실물 분석 성공으로 확대하지 않는다. Android 자동 통합 시험·실물 전체 기능 회귀·카메라/권한·TalkBack·실제 AI 응답/사진 품질·release/Play 배포는 이번에 수행하지 않았다. 현재 APK는 사용자의 개발/시험용이며 배포용 Play Integrity/release 구성을 새로 확정하지 않는다.
