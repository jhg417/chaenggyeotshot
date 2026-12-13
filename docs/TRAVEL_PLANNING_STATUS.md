# 여행 준비 탭과 준비 도구

2026-11-23 · PROJECT_CONTEXT 1.51 · AC-136~138

짐닷의 공개 소개에서 여행지·날짜를 입력하고 준비물을 추천받는 흐름을 참고했다. 챙겼샷은 기존 표지, 사진 확인과 직접 체크를 살려 별도의 여행 준비 화면을 구성했다. [짐닷 공식 소개](https://zimdot.app/)

## 사용 흐름

1. 앱을 열면 **여행 요약**(기존 **여행 준비**)에서 저장한 여행의 일정, D-day, 현지 날씨와 점검 진행률을 확인한다. 여행지·날짜는 **새 여행** 또는 **여행 정보 수정**에서 입력한다. 두 날짜는 함께 저장하며 당일 여행을 허용한다.
2. 새 여행에서 여행지를 입력하고 저장을 누르면 도시 이름으로 검색한다. 동명 도시는 같은 입력칸 아래에서 선택한다. 확인된 도시의 날씨는 여행 저장 성공 후 조회한다. 조회 실패나 도시 미확정 시 **날씨 연결 없이 저장**으로 계속할 수 있다. 도시를 선택한 여행은 **여행 요약** 진입 시 해당 좌표의 날씨를 불러오며 같은 여행·일정의 결과는 15분간 재사용한다. 이전 버전의 여행은 도시 표기가 정확히 일치할 때 자동으로 연결한다. 수동 입력 후 날씨 연결 없이 저장한 새 여행은 **날씨 확인**으로 조회한다. 지역·일정·예보에서 제안한 준비물은 항목별로 추가한다.
3. **내 여행**에는 기존 여행 표지와 가져오기가 있다. 점검 화면에서 준비물 카테고리를 편집하거나 접을 수 있다. 사진 후보 검토는 제안 카테고리를 수정할 수 있고, 유효한 위치가 있는 사진 근거는 확대 화면에 표시된다.
4. 점검 화면의 여행 메뉴에서 **체크리스트 공유**를 눌러 현재 단계 목록을 확인한다. 메모는 선택 시 포함한다. Android 공유 메뉴에서 목적지를 사용자가 고른다.
5. **여행 준비 도우미**는 동의 창에 전송 내용을 표시한다. 준비물 이름 포함은 별도 선택이며 제안은 사용자가 추가 시 저장한다. **점검 기록**에서 과거 스냅샷을 계속 본다.

## 주요 파일

| 위치 | 역할 |
| --- | --- |
| `lib/features/trips/travel_dashboard.dart`, `trip_plan_fields.dart`, `trip_workspace.dart` | 새 탭, 일정 입력, 점검·도우미·공유 연결 |
| `lib/features/trips/trip_repository.dart`, `trip_import_store.dart`, `lib/features/storage/` | SQLite v13, UID 저장 경계와 데이터 보존 |
| `lib/features/travel_tools/`, Android `MainActivity.kt` | 날씨·추천, 텍스트 미리보기와 Android 공유 |
| `lib/features/open_items/`, `lib/features/photos/photo_zoom_viewer.dart` | 분류 후보·선택적 사진 위치와 좌표 변환 |
| `lib/features/travel_assistant/`, `lib/features/analysis/firebase_analysis_gateway.dart` | 기존 Firebase AI Logic을 사용하는 도우미와 전송 확인 |

## 검증과 배포 전 확인

- `flutter analyze --no-pub` 문제 0건. 별도 복사본에서 `flutter test --no-pub --concurrency=3`로 709개 통과, 보존한 실제 v4 DB 파일을 요구하는 조건부 시험 1개 건너뜀. 도시 이름 보완 후 대시보드·날씨·공유 관련 10개 재검증 통과. PC Flutter 다시 로드 성공 및 런타임 오류 이벤트 0건.
- 합성 여행 화면을 PC에서 캡처했고 320dp·글자 크기 200%에서도 렌더링을 확인했다. 기존 Firebase 설정의 Android 디버그 APK 빌드에 성공했다. APK는 `build/app/outputs/flutter-apk/app-debug.apk`에 있다.
- Android 에뮬레이터의 별도 앱 ID에 합성 여행·메모리 DB를 사용했다. D-14와 세 탭을 표시하고 출발 점검에서 공유 미리보기 → Android 공유 메뉴 → 취소를 확인했다. 받는 앱을 선택하지 않았고 기존 설치 앱과 SQLite는 보존했다.
- PC에서는 합성 자료로 기본 탭·D-14, 여행 생성·편집 날짜 검증, 카테고리·검색·점검 상태, AI 모의 응답과 공유 미리보기를 확인했다. 실제 원본 DB나 사용자 사진에는 접근하지 않았다. 별도 v12 DB에서 v13 마이그레이션과 롤백을 검증했다.
- 날씨 API는 공개 테스트 도시 베를린의 검색·예보 응답을 확인했다. 국내 도시 별칭 검색을 보완한 뒤 Android 에뮬레이터의 합성 여행에서 부산광역시 선택과 현지 날씨 표시도 확인했다. 사용자 여행 자료는 쓰지 않았다. Open-Meteo 무료 서비스는 비상업용이며 디버그판에서 명시 조회로 사용한다. 비상업 조건을 충족하는 릴리스에서만 `ENABLE_NONCOMMERCIAL_WEATHER=true`를 지정한다. [Open-Meteo 이용약관](https://open-meteo.com/en/terms) · [예보 API](https://open-meteo.com/en/docs) · [도시 검색 API](https://open-meteo.com/en/docs/geocoding-api)
- 체크리스트 공유는 텍스트를 Android 공유 메뉴에 전달하는 방식이다. 초대 링크·담당자 지정·실시간 동기화에는 서비스 접근 권한, 참여자 보호와 저장 정책 결정이 필요하다.
- 사진 테두리 위치와 도우미 응답은 모의 데이터로 검증했다. 실제 AI 호출·사진 품질 시험, 실물 휴대전화와 운영 배포는 보류했다.
