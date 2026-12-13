# 동행자 공유와 Firebase Spark

## 로컬 검증

이 폴더의 실행 스크립트는 고정 프로젝트 `demo-chaenggyeotshot-share`와 로컬 Firebase 에뮬레이터를 사용한다. Node.js 22와 Java 21 이상을 준비한다.

```powershell
npm.cmd --prefix shared_backend ci
# 합성 계정으로 전체 검사 후 종료
./shared_backend/run_emulators.ps1 -Test
# Android 앱과 함께 수동 확인할 때는 실행 상태를 유지
./shared_backend/run_emulators.ps1
```

기본 Java가 17이면 스크립트에 `-JavaHome 'C:/Program Files/Android/Android Studio/jbr'`를 붙인다. 이미 설치한 Firebase CLI JavaScript 진입점을 사용하려면 `-CliJs`에 파일 경로를 넘긴다. 현재 구성은 Auth, Firestore, 정적 Hosting만 시작한다. 과거 functions 폴더는 참고용으로만 남아 있으며 현재 빌드와 배포 설정에서 사용하지 않는다.

| 서비스 | PC 로컬 포트 |
| --- | --- |
| Auth | 9099 |
| Firestore | 8087 |
| Hosting | 5000 |

Android Emulator는 호스트에 `10.0.2.2`로 연결한다. PC의 브라우저에서 `http://127.0.0.1:5000/invite/`를 열어 미설치 화면을 확인할 수 있다. 초대 링크 복사 버튼은 올바른 프래그먼트를 포함한 HTTPS 주소에서 나타난다. 로컬 합성 계정과 자료만 사용하며 기존 SQLite 파일에 접속하지 않는다.

실서비스 Android App Links 검증에는 확정된 HTTPS 도메인에서 제공하는 `/.well-known/assetlinks.json`에 실제 배포 앱 패키지와 서명 인증서 SHA-256 지문이 필요하다. Android는 Dart 옵션 `SHARED_INVITE_HOST`를 초대 링크 필터에도 사용한다. 별도로 Gradle 속성 `sharedInviteHost`를 지정한 경우 두 값이 다르면 빌드를 중단한다.

## 개인 휴대폰용 APK

저장소 루트의 `tool/build_phone.ps1`은 기존 Firebase 프로젝트 설정을 사용해 개인 비상업용 날씨, AI와 실시간 공유 클라이언트를 켠다. 기본 초대 호스트는 `chaenggyeotshot.web.app`이다. 일반 빌드의 기본값은 바꾸지 않는다.

2026-12-14 서울 기본 DB에 Spark용 규칙을 배포하고 초대 링크를 연결했다. [운영 확인 결과](../docs/SHARED_CHECKLIST_STATUS.md)를 참조한다. `public/.well-known/assetlinks.json`은 현재 개인용 APK의 공개 서명 지문만 허용한다. 향후 스토어 배포용 서명을 사용할 때에는 실제 앱 서명 인증서와 링크 연결을 다시 검증한다.

```powershell
./tool/build_phone.ps1 -Mode release -AndroidSdk "$env:LOCALAPPDATA/Android/Sdk"
```

산출물은 `outputs/chaenggyeotshot-phone-release.apk`다. 기존 개인 기기용 서명, 패키지명, 앱 링크 호스트와 모드를 검사한다. `-Mode debug`는 기존에 App Check 개발 기기로 등록한 본인 기기에서만 사용하는 시험용이다. 둘은 같은 패키지다. 이 스크립트는 배포, 인증 변경, AI 요청이나 기기 설치를 수행하지 않는다.

운영 연결 전에는 Firebase 프로젝트의 사용 요금제, 기존 Hosting 사이트와 Firestore 접근 규칙, 기본 DB, App Check 및 발신·수신 기기의 인증 조건을 확인한다. 공유를 위해 Cloud Functions를 배포하거나 결제를 연결할 필요가 없다. 기존 규칙과 사이트를 무조건 덮어쓰거나 개발 인증서를 운영 호스트에 임의로 연결하지 않는다. 실제 배포 후 Android 링크 자동 연결, 앱 내 초대 링크 입력, 서로 다른 두 계정의 동시 변경과 초대 재사용 거절을 확인한다.

## 공유 동작과 데이터 경계

- 로그인한 사용자가 선택해 발행한 이름, 물품, 단계 대상 및 직접 체크만 공유한다. 개인 SQLite DB, 사진, 메모, 점검 기록, 여행 도우미는 그대로 남는다.
- 초대는 32바이트 보안 난수로 생성한다. HTTPS 주소의 프래그먼트에는 원문을, Firestore의 문서 ID에는 SHA-256 해시만 사용한다. 초대 전체 조회는 불허한다. 수락 전에는 공유용 이름만 화면에 표시한다.
- 발급 시각은 서버 타임스탬프로 저장하며 보안 규칙이 요청 시각을 기준으로 48시간을 검사한다. 초대 사용, 목록 인원, 참여자 정보, 본인의 목록 색인이 함께 반영돼야 참여가 성립한다. 재참여 시 새 초대의 해시가 새 참여 세대가 된다.
- 현재 참여 세대와 출발 또는 복귀의 변경 번호를 확인한다. 소유자만 발행, 항목 편집, 초대 관리, 추방, 공유 종료를 할 수 있다. 한 목록당 100개 물품, 소유자 포함 8명, 동시에 유효한 초대 7개, 사용자당 15분에 발행 6회를 허용한다.
- 이전 서버의 요청별 호출 제한을 그대로 제공하지는 않는다. 무료 사용량은 프로젝트 전체가 공유한다. 상세 화면이 열려 있는 동안 구독 외에 15초마다 서버에서 권한을 확인한다. 오프라인 쓰기는 대기열에 넣지 않는다.
- 공유 종료 시 참여자 색인과 회원 및 물품 문서를 함께 삭제한다. 닫힌 목록 ID와 사용 종료된 초대 해시의 재사용을 막는 표식은 남긴다. 재시도를 위한 계정별 요청 해시와 결과는 7일간 재사용하며 자동 삭제 작업은 실행하지 않는다.
- 운영 반영 전 기존 보안 규칙과 사이트를 보존해 병합한다. 이전 Functions 시험 방식의 원격 목록이나 미사용 초대가 운영에 있다면 새 필드와 발급 시각을 먼저 대조하고 별도 이관 전에는 전환하지 않는다. 이전 원격 문서를 앱이 자동으로 변환하지 않는다. 기존 링크의 형식과 앱 안에서 붙여넣는 방식은 유지된다.

## Android 두 계정 통합 시험

위 로컬 서비스를 실행한 다음 별도 시험용 Android 가상 기기에서만 실행한다. Flutter 통합 시험의 종료 정리 단계가 기본 패키지 제거를 시도할 수 있어 개인 자료가 들어 있는 기기에서는 실행하지 않는다.

```powershell
adb -s emulator-5590 reverse tcp:9099 tcp:9099
adb -s emulator-5590 reverse tcp:8087 tcp:8087
flutter test -d emulator-5590 --dart-define=USE_SHARED_EMULATORS=true --dart-define=USE_AUTH_EMULATOR=true --dart-define=ENABLE_SHARED_CHECKLISTS=true integration_test/spark_sharing_test.dart
```
