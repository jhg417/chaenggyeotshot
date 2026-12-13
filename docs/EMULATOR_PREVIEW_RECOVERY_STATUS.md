# 에뮬레이터 검증용 앱 오설치 원인·복구

2026-11-15 · 중요 물품 설계 요청과 함께 보고된 실행 문제 대응

## 변경사항

1. 지난 PC 검증 명령의 기기 지정 오류로 모의 앱이 에뮬레이터에 설치된 사실을 확인했다.
2. 기존 DB·사진을 PC 로컬 Git 제외 폴더에 보존하고 기기와 해시를 비교했다.
3. 제품 코드 변경 없이 정상 진입점을 빌드해 `adb install -r --user 0`으로 업데이트했다.
4. 실제 v10→v11에서 기존 테이블·행·ID·체크·판정·기록과 사진 5개의 보존을 확인했다.
5. Git 제외 검증 도구에 긴 기기 옵션과 실제 대상 검사를 넣고 이전 보고를 정정했다.

## 원인과 영향

`work/trip-import-implementation-2026-11-14/host_reload.py`는 PowerShell의 Flutter wrapper에 `-d flutter-tester`를 전달했다. wrapper가 advanced function의 공통 `Debug` 옵션으로 `-d`를 소비해 Flutter에는 `-d`가 전달되지 않았다. 실제 `app.start.params.deviceId`를 확인하지 않은 채 도구가 PC 호스트 실행으로 보고한 것도 문제였다.

설치된 APK와 당시 빌드 APK의 SHA-256이 같았고 kernel에 `host_preview.dart`·`_PreviewController`가 있으며 정상 `bootstrap.dart`는 없었다. 화면에서도 실제 인증·저장소가 없는 모의 생성창만 열렸다. 이 문제는 Codex의 검증 실행 경로에서 발생했다. 사용자 Firebase 설정 오류나 자료 손상으로 판단하지 않는다.

이는 [이전 여행 가져오기 보고](TRIP_ITEM_IMPORT_STATUS.md)의 호스트 실행 설명을 정정한다. 그 보고의 별도 PC 단위/화면 시험·정적 분석 결과를 이번에 다시 수행한 것으로 주장하지 않는다.

## 실제 수행과 결과

대상은 연결된 `emulator-5554`의 `com.example.chaenggyeotshot` 한 개다. 실물 기기·다른 앱·인증 저장소에는 접근하지 않았다. APK·사진·DB·화면의 원문이나 비밀 인증값은 문서에 넣지 않는다.

| 확인 | 수행·결과 |
|---|---|
| PowerShell 인수 재현 | 동일 parameter 선언의 별도 probe에서 `-d`는 Debug에 바인딩되고, `--device-id=flutter-tester`는 Flutter 인수에 온전히 남는 것을 확인 |
| 업데이트 전 보존 | 앱 종료 후 허용된 DB/저널·앱 사진만 tar로 복사. 경로/링크 검증·파일 SHA-256·읽기 전용 integrity/FK 확인. v10·31테이블(Android 보조 포함)·사진 5개 정상 |
| 정상 앱 빌드 | 기존 locked Flutter wrapper로 아래 명령 수행, 종료 0. 기존 Firebase 플러그인 4개의 향후 Kotlin Gradle 전환 안내 외 빌드 실패 없음 |
| APK 확인 | 정상 bootstrap 포함, host_preview·모의 controller 제외. 설치 후 APK 해시가 새 정상 APK와 일치 |
| 제거 없는 업데이트 | `adb -s emulator-5554 install -r --user 0 build/app/outputs/flutter-apk/app-debug.apk` → Success. 실패 시 제거 fallback 없음 |
| 실행 관찰 | `.MainActivity`의 `am start -W` → Status: ok. 기존 로그인 상태의 여행 목록·여행 상세·저장 체크·사진 영역이 열리는 것을 관찰. 저장/체크/분석 버튼은 누르지 않음 |
| 업데이트 후 비교 | v11·32테이블(Android 보조 포함). 기존 31테이블의 전체 기존 값/DDL/인덱스/시퀀스 동일, 새 `trip_import_receipts`만 추가. 사진 5개 바이트 동일, integrity/FK 정상 |
| 제품 파일 보존 | 시작 전 기존 소스·설정·자산·시험·AGENTS/PROJECT_CONTEXT를 포함한 223개 경로의 SHA-256/파일 상태가 동일 |

```text
flutter build apk --debug --no-pub --target-platform=android-arm64,android-x64 --target=lib/main.dart --dart-define-from-file=firebase.local.json --dart-define=ENABLE_FIREBASE_AI=true --dart-define=USE_AUTH_EMULATOR=false
```

Firebase 관련 옵션은 기존 정상 앱 설정이다. AI를 직접 호출해 확인한 결과가 아니며 실제 생성 요청은 하지 않았다. 정상 앱 실행에서 일어난 v11 업그레이드는 이미 승인·구현된 이전 여행 가져오기 마이그레이션이다. **중요 물품의 제안 v12는 적용하지 않았다.**

로컬 보존본과 비교 결과는 Git 제외 `work/important-item-design-2026-11-15/device-preservation/`에 있다. 원격 파일과 PC 사본의 해시를 비교한 뒤 읽기 전용 검사를 사용했다. DB 초기화·앱 제거·자동 복원·원래 자료에 대한 시험 쓰기는 하지 않았다. APK 업데이트와 정상 실행으로 인한 SQLite 버전/추가 테이블 변경을 기존 자료 값 보존과 구분한다.

## 검증 도구 보완과 남은 범위

이전 가져오기 및 같은 패턴의 UI 검증 helper 두 개에 `--device-id=flutter-tester`와 실제 `deviceId` 불일치 시 중단 검사를 넣었다. 이 helper들은 Git 제외 work 도구이며 제품 코드/설정이 아니다. 수정 후 helper 자체는 다시 실행하지 않았다. 긴 옵션의 전달은 별도 probe에서 확인했지만, 수정된 helper의 PC 호스트 실행 성공까지 검증한 것은 아니다.

정상 앱은 에뮬레이터에서 다시 열어두었다. 전체 사용자 흐름·Android 자동 통합·실물 점검·실제 AI·사진 품질 시험은 이번 복구에서 수행하지 않았다. 새로운 중요 물품 기능은 [설계안](superpowers/specs/2026-11-15-important-items-design.md)만 작성한 상태다.
