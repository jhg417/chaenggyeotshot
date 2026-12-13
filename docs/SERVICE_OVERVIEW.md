# 챙겼샷 서비스 종합 보고서

2026년 12월 14일 기준, Android 1.0.0+1 휴대폰용 Spark 릴리스

챙겼샷은 출발할 때 만든 준비물 목록을 숙소에서 짐을 다시 챙길 때도 쓰는 Android 앱이다. 사진으로 물건을 찾고, 실제로 가방에 넣었는지는 사용자가 확인한다.

> 이 문서에서 `work/`와 `outputs/`로 시작하는 경로는 개발 환경의 로컬 검증 기록이다. 앱 실행 방법과 최신 설정은 [README](../README.md)를 참고한다.

`work/release-final/shots/finalHome.png`

**어떤 문제를 해결하나**

여행 전에는 필요한 물건을 빠뜨리기 쉽다. 돌아올 때는 처음 무엇을 가져왔는지 기억하기 어렵다. 챙겼샷은 같은 물품에 출발과 복귀 체크를 따로 저장해 두 시점의 차이를 보여준다.

**어디까지 구현했나**

개인 여행 관리, 사진 후보 검토, 직접 점검과 기록 조회를 구현했다. 동행자 공유용 서버와 초대 링크도 운영 환경에 적용했다.

**무엇을 더 확인해야 하나**

직접 설치용 앱 인증 설정을 운영에 반영했다. 휴대폰에서의 인증 성공과 사진 분석 및 도우미의 실제 응답, 두 실물 휴대폰 사이의 공동 점검은 검증이 남아 있다.

### 이 문서에서 확인할 수 있는 내용

- 02   사용 흐름과 구현 범위
- 03   시스템 아키텍처
- 04–05   사진 분석과 실사진 시험
- 06   데이터 보존과 복구
- 07–08   날씨, 도우미와 실시간 공유
- 09–10   검증 결과와 배포 전 확인 사항

**근거 자료**

- `outputs/chaenggyeotshot-phone-checks.txt`
- [docs/SHARED_CHECKLIST_STATUS.md](../docs/SHARED_CHECKLIST_STATUS.md)
- [pubspec.yaml](../pubspec.yaml)

## 02. 여행 하나를 출발부터 복귀까지 관리한다

여행 요약, 내 여행, 준비물, 점검 기록, 여행 도우미가 선택한 여행을 중심으로 이어진다. 사진 분석 없이도 목록을 만들고 두 번의 점검을 끝낼 수 있다.

`work/release-final/shots/finalLib.png`
`work/release-final/shots/finalPack.png`
[점검 기록 검수 화면](screens/finalHistory.png)

| 사용 단계 | 사용자가 하는 일 | 앱이 처리하는 일 |
|---|---|---|
| 계정과 여행 | 이메일로 가입하거나 로그인한다. 여행지와 일정을 정한다. | 비밀번호 재설정과 계정별 자료 분리를 지원한다. 이전 여행의 물품도 골라 가져올 수 있다. |
| 출발 준비 | 물품을 입력하거나 사진에서 찾은 후보의 이름과 수량을 확인한다. | 카테고리, 중요 표시, 메모와 검색을 지원한다. 출발 체크를 자동 저장한다. |
| 여행 중 | 날씨와 추천 물품을 확인한다. 동행자와 공유할 물품을 고른다. | 선택한 날과 시간에 맞춰 추천한다. 발행한 목록은 동행자와 함께 점검한다. |
| 복귀 점검 | 복귀 대상을 정하고 현지 구입품을 추가한다. 필요하면 사진으로 대조한다. | 출발 때의 직접 체크와 분리한다. 복귀에서 제외한 물품도 개인 목록에 남는다. |
| 기록 조회 | 미완료 물품이 있어도 점검 결과를 저장한다. | 날짜와 단계별로 당시 체크, 포함한 사진과 판정 근거를 다시 보여준다. |

> 예를 들어 충전기를 출발 때 체크했더라도 복귀 때는 미확인으로 시작한다. 여행지에서 산 기념품은 복귀에만 추가할 수 있다.

**근거 자료**

- [PROJECT_CONTEXT.md](../PROJECT_CONTEXT.md)
- [lib/features/trips/trip_models.dart](../lib/features/trips/trip_models.dart)
- [lib/features/trips/trip_workspace.dart](../lib/features/trips/trip_workspace.dart)
- [lib/features/auth/firebase_auth_gateway.dart](../lib/features/auth/firebase_auth_gateway.dart)

## 03. 개인 기록은 기기에, 공동 점검은 Firestore에

Flutter 앱이 개인 데이터와 공유 데이터를 서로 다른 경로로 처리한다. 계정은 Firebase Authentication으로 확인하고, 공유할 물품을 사용자가 선택했을 때만 공동 목록을 만든다.

~~~mermaid
flowchart TB
  UI["Flutter 화면과 상태 관리"] --> Session["계정, 여행, 단계와 요청 시점 확인"]
  Auth["Firebase Authentication"] --> Session
  Session --> Repo["SqliteTripRepository"]
  Repo --> Data["SQLite v16 및 앱 전용 사진 파일"]
  Session -->|전송 동의| AI["Firebase AI Logic"]
  AI --> Model["Gemini Developer API"]
  Session -->|선택 발행과 실시간 구독| Share["Firestore 트랜잭션과 보안 규칙"]
  Host["Firebase Hosting의 HTTPS 초대 링크"] -->|Android App Links| UI
  Session --> Weather["Open-Meteo"]
  Session --> Cover["Wikidata 및 Wikimedia Commons"]
~~~

### 코드에서 각 계층이 맡는 일

| 계층 | 주요 구성 요소 | 처리 원칙 |
|---|---|---|
| 시작과 인증 | main.dart, bootstrap.dart, app.dart | 실행 설정에 맞는 서비스를 연결하고 로그인한 계정에 맞춰 화면을 연다. |
| 화면과 상태 | TripController, TripDetailController, Navigator | 여행과 점검 단계를 구분한다. 다른 여행이나 계정으로 넘어간 뒤 도착한 응답을 걸러낸다. |
| 기기 저장 | SqliteTripRepository, 사진 파일 저장소, StorageHealth | 사용자 소유권과 저장 가능 상태를 검사한다. 관련 데이터는 트랜잭션으로 함께 저장한다. |
| 외부 서비스 | FirebaseAnalysisGateway, FirebaseSharedGateway, 날씨 및 표지 조회 모듈 | AI 전송 동의, 공유 멤버 권한, 공개 데이터 조회 조건을 각각 적용한다. |

> Flutter 3.47.5와 Dart 3.13.4를 사용한다. 개인 데이터는 SQLite로 관리한다. 현재 공유 배포에는 자체 API 서버와 Cloud Functions가 필요하지 않다.

**근거 자료**

- [lib/bootstrap.dart](../lib/bootstrap.dart)
- [lib/features/trips/trip_controller.dart](../lib/features/trips/trip_controller.dart)
- [lib/features/trips/trip_repository.dart](../lib/features/trips/trip_repository.dart)
- [shared_backend/firebase.json](../shared_backend/firebase.json)
- `outputs/chaenggyeotshot-final-review/verification.txt`

## 04. 사진에서 찾은 물건을 사용자가 검토한다

처음 준비할 때는 물품 후보를 찾고, 이미 목록이 있으면 선택한 물품이 사진에 보이는지 대조한다. 두 기능 모두 분석을 시작하기 전에 전송할 내용을 보여준다.

[전송 전 확인 검수 화면](screens/photoConsent.png)
[후보 검토 검수 화면](screens/candidates.png)
[사진 판정 근거 검수 화면](screens/verdict.png)

검수 화면은 합성 응답을 사용한 예시다. 후보 발견에는 사진과 분석 지시를 보내고, 목록 대조에는 사용자가 선택한 대상 정보도 포함한다.

### 사진에서 목록으로 이어지는 과정

1. **사진 선택**  출발과 복귀 사진을 분리해 단계별로 1~3장을 고른다. 원본은 보존하고 전송용 PNG의 긴 변을 최대 1,024px로 조정한다.
2. **전송과 검사**  사용자가 동의하면 Firebase AI Logic을 통해 gemini-3.5-flash-lite에 한 번에 요청한다. 앱은 결과 형식, 사진 번호, 대조 대상 ID와 인식 좌표의 유효성을 검사한다.
3. **발견과 대조**  발견은 한 번에 최대 20개 후보, 대조는 선택한 최대 20개 항목을 다룬다. 직접 만든 개인 목록 전체에 20개 제한을 적용하지 않는다.
4. **검토와 반영**  후보와 수량을 확인해 등록한다. 같은 이름의 기존 물품은 별도 추가를 선택할 수 있다. 사진별 근거와 사용자 수정값을 보관하고 원래 판정으로 복원할 수 있다.

> 앱은 좌표가 있는 사진에만 인식 영역을 표시한다. 요청 실패나 결과 누락은 ‘확인되지 않음’으로 바꾸지 않는다. 분석이 끝나도 직접 체크는 그대로다.

**근거 자료**

- [lib/features/open_items/open_coordinator.dart](../lib/features/open_items/open_coordinator.dart)
- [lib/features/open_items/open_models.dart](../lib/features/open_items/open_models.dart)
- [lib/features/analysis/analysis_image.dart](../lib/features/analysis/analysis_image.dart)
- [lib/features/analysis/firebase_analysis_gateway.dart](../lib/features/analysis/firebase_analysis_gateway.dart)
- [test/open_analysis_flow_test.dart](../test/open_analysis_flow_test.dart)

## 05. 사진 크기를 줄이자 분석 대기 시간이 짧아졌다

2026년 11월 8일, 같은 실사진 3장을 한 묶음으로 두 해상도에서 각각 3회씩 분석했다. 준비를 포함한 평균 시간은 40.834초에서 25.255초로 약 38.2% 줄었다.

준비 포함 평균은 1,536px에서 40.834초, 1,024px에서 25.255초였다.

| 측정 항목 | 1,536px | 1,024px |
|---|---|---|
| 준비 포함 시간, 1회차 | 44.193초 | 24.942초 |
| 준비 포함 시간, 2회차 | 40.181초 | 26.694초 |
| 준비 포함 시간, 3회차 | 38.128초 | 24.128초 |
| 요청에서 응답까지 평균 | 38.056초 | 22.594초 |
| 요청 구간이 40초를 넘은 횟수 | 3회 중 1회 | 3회 중 0회 |
| 전송용 PNG 3장 합계 | 2,852,252바이트 | 1,302,101바이트 |

### 속도와 인식 품질을 따로 읽어야 하는 이유

두 조건 모두 매회 주요 물품의 사진별 관찰 기준 12건을 모두 포함했다. 충전 케이블은 1,536px에서 3회 중 2회 별도 물품으로 분리했지만, 1,024px에서는 매번 충전기 설명에만 포함했다. 1,024px에서 칫솔 색을 잘못 설명한 사례도 한 번 있었다.

전송용 이미지의 합계 용량은 약 54.3% 줄었다. 입력 토큰은 여섯 번 모두 3,645개로 같았다. 이미지 파일이 작아진 만큼 이용 비용도 줄었다고 해석할 근거는 없다.

앱은 1,024px를 기본값으로 사용한다. 생성 요청의 제한 시간 40초는 사진 준비 뒤부터 적용된다. 비교 시험은 응답을 최대 120초까지 관찰했으며, 화면 조작과 DB 저장 시간은 제외했다.

> 동일 사진을 반복한 소규모 시험이다. 이 결과로 일반적인 인식 정확도나 최신 기기의 응답 시간을 보장할 수 없다. 이번 문서 작성 중에는 AI를 호출하지 않았다.

**근거 자료**

- [docs/OPEN_RESOLUTION_1024_TRIAL_STATUS.md](../docs/OPEN_RESOLUTION_1024_TRIAL_STATUS.md)
- [docs/ANALYSIS_1024_DEFAULT_STATUS.md](../docs/ANALYSIS_1024_DEFAULT_STATUS.md)
- [lib/features/analysis/analysis_models.dart](../lib/features/analysis/analysis_models.dart)
- [lib/features/analysis/analysis_coordinator.dart](../lib/features/analysis/analysis_coordinator.dart)

## 06. 현재 목록을 바꿔도 저장한 기록은 남는다

개인 자료는 로그인 계정과 여행을 기준으로 분리한다. 사진을 교체하거나 물품을 수정할 때 과거에 무엇을 확인했는지 추적할 수 있도록 당시의 정보와 현재 상태를 따로 저장한다.

| 저장 대상 | 기기 안의 저장 위치 | 변경할 때 지키는 조건 |
|---|---|---|
| 여행과 표지 | SQLite v16의 trips, trip_covers | 일정과 날씨 연결 정보를 저장한다. 여행 표지와 준비물 판정용 사진을 구분한다. |
| 물품과 체크 | packing_items 및 단계별 점검 정보 | 출발과 복귀 체크를 따로 보관한다. 복귀 대상에서 제외한 뒤 다시 포함해도 이전 체크값을 유지한다. |
| 사진과 분석 | 앱 전용 파일, 분석 결과와 사진별 근거 테이블 | 현재 사진과 분석 당시 사진을 구분한다. 사진 위치와 원래 AI 판정, 수동 수정값을 구분한다. |
| 점검 기록 | 저장 당시 항목과 판정 정보, 별도 보관한 사진 사본 | 여행을 삭제해도 저장한 기록은 유지한다. 사진을 읽지 못하면 현재 읽기 상태와 당시 판정을 나눠 표시한다. |
| 여행 도우미 | travel_chat_turns | 여행별 질문과 답변을 저장하고 요청 ID로 중복 저장을 막는다. |

### 저장 오류가 나면 어떻게 되나

기존 DB가 사라졌거나 손상이 의심되면 빈 DB를 만들어 덮어쓰지 않는다. 보호 상태에서 저장과 분석을 멈추고, 자료 검사 통과 후 사용자가 다시 사용을 선택해야 재개한다. 사진 재읽기는 AI 요청을 새로 보내지 않는다.

### 과거 데이터로 검증한 결과

v4, v8, v9 보존본의 사본을 각각 v16으로 올리고 다시 열었다. 기존 열 값과 사진 연결이 일치했고 외래 키 오류는 0건이었다. 원본 파일 16개의 해시 변화도 없었다. 별도 Pixel 9 Pro 업데이트 전후에는 DB 파일 2개와 사진 12개가 일치했다.

> 동일 기기에서 앱을 업데이트한 결과다. 다른 기기에 로그인해도 개인 여행과 사진이 자동 복원되지 않는다. 기존 앱을 삭제하거나 데이터를 초기화하면 기기 자료를 잃을 수 있다.

**근거 자료**

- [lib/features/storage/storage_database.dart](../lib/features/storage/storage_database.dart)
- [lib/features/storage/storage_health.dart](../lib/features/storage/storage_health.dart)
- [lib/features/records/record_evidence_store.dart](../lib/features/records/record_evidence_store.dart)
- `outputs/chaenggyeotshot-final-review/verification.txt`
- `work/spark/preserved.log`

## 07. 여행지와 시간을 기준으로 준비물을 추천한다

여행지 날씨를 확인하고, 선택한 날짜와 시간에 맞는 물품을 목록에 추가하거나 도우미에게 이어서 질문할 수 있다. 날씨 조회와 AI 질문은 서로 다른 요청이다.

`work/release-final/shots/weather.png`
`work/release-final/shots/finalChat.png`

**여행지와 표지**

Open-Meteo에서 동명 도시를 구분한다. 선택한 지역에 맞는 관광지 사진은 Wikidata와 Wikimedia 자료에서 최대 3장까지 찾는다. 사용자가 직접 앨범 사진을 고를 수도 있다.

**예보와 추천**

출발 전에는 출발일, 여행 중에는 현지 오늘을 우선한다. 오늘은 현지 현재 시각부터, 다른 날짜는 0시부터 예보를 보여준다. 출발일 예보가 없으면 오늘 날씨를 따로 볼 수 있다.

### 사용자가 확인하고 전송하는 정보

도우미의 전송 화살표를 누르면 별도 확인 없이 질문을 한 번 보낸다. ‘Google AI에 보내는 정보’에서 여행지, 일정, 날씨, 함께 보낼 이전 문답을 확인할 수 있다. 준비물 이름은 직접 선택한 경우에만 이번 전송에 최대 20개 포함한다. 질문은 320자 이내, 전체 전송 내용은 UTF-8 기준 12,000바이트 이내다. 한도를 넘는 이전 문답은 오래된 순으로 제외한다.

| 검증 대상 | 확인 결과 | 남은 확인 |
|---|---|---|
| 공개 날씨 API | 런던의 현지 시간대, 시간별 336개와 일별 14개 예보 수신 | 모든 도시의 예보와 관광지 표지 제공은 보장되지 않는다. |
| 도우미 | 합성 응답으로 전송 확인, 결과 처리, 여행별 대화 저장과 복구 시험 | 현재 휴대폰용 APK에서 실제 AI 응답 속도와 내용은 미확인이다. |

> 현재 APK는 비상업용 날씨 기능을 켠 개인용 빌드다. 상업 배포 전 날씨 서비스 이용 조건과 각 표지의 저작자 표시 조건을 확인해야 한다.

**근거 자료**

- [lib/features/travel_tools/travel_weather_service.dart](../lib/features/travel_tools/travel_weather_service.dart)
- [lib/features/trips/city_cover_service.dart](../lib/features/trips/city_cover_service.dart)
- [lib/features/travel_assistant/travel_assistant_gateway.dart](../lib/features/travel_assistant/travel_assistant_gateway.dart)
- [도우미 전송 정보와 준비물 선택](../lib/features/travel_assistant/assistant_send_options.dart)
- `outputs/chaenggyeotshot-final-review/tests.txt`

## 08. 공동 점검과 목록 복사를 구분한다

동행자가 체크한 결과를 함께 보려면 ‘동행자와 함께 체크’를 선택한다. 개인 여행의 전체 자료를 동기화하지 않고, 발행한 공유 목록만 참여자에게 실시간으로 보여준다.

| 공유 방식 | 받는 정보 | 이후 변경 반영 |
|---|---|---|
| 실시간 공동 점검 | 공유용 이름, 선택한 물품의 이름과 수량, 분류, 단계 대상, 두 체크값 | 같은 공유 목록에서 양쪽이 변경을 확인한다. 개인 원본과는 별개다. |
| 복사용 링크 | 여행명과 선택한 물품 이름, 수량을 담은 독립 사본 | 저장 후 각자 관리한다. 링크는 만료되지 않아 전달 대상에 주의한다. |
| 텍스트 보내기 | 현재 단계의 이름, 수량, 완료 여부와 선택한 경우 메모 | 보낸 시점의 내용만 남는다. 수신자가 앱을 쓰지 않아도 된다. |

### 초대에서 체크 반영까지

1. **발행**  내 여행의 카드 메뉴에서 ‘동행자와 함께 체크’를 눌러 공유 목록을 만든다. 실시간 목록에는 사진, 메모, 여행지, 개인 기록과 AI 판정을 넣지 않는다.
2. **초대**  ‘초대 관리’에서 링크를 발급한다. 앱은 무작위 토큰을 만들고 서버에는 SHA-256 해시를 사용한다. 서버 시각으로 48시간 동안 한 번만 수락할 수 있다.
3. **참여**  로그인한 수신자가 공유 이름을 보고 참여를 확정한다. 앱이 자동으로 열리지 않으면 ‘내 여행 → 함께 챙기는 여행 → 초대 링크 입력’에 링크 전체를 붙여넣는다.
4. **동기화**  Firestore가 출발과 복귀를 따로 갱신한다. 보안 규칙은 계정과 현재 참여 자격, 단계별 변경 번호를 검사한다. 오래된 요청은 거절하므로 최신 상태를 다시 확인한다.

### 서비스가 적용하는 제한

목록당 물품 100개, 소유자 포함 8명, 동시 유효 초대 7개까지 지원한다. 사용자는 15분 동안 최대 6개 목록을 발행할 수 있다. 소유자는 항목 편집, 초대 취소, 참여자 제거와 공유 종료를 관리한다. 서버 연결이 끊기면 공유 내용을 숨기고 다시 연결하도록 안내한다.

### 동일한 링크를 두 사람이 동시에 누르면

초대 사용 처리, 참여자 등록과 목록 인원 갱신을 한 트랜잭션으로 묶었다. 한 명이 먼저 수락하면 다른 사람은 새 링크가 필요하다. 로컬 시험에서 동시 수락과 사용된 링크의 재사용을 검증했다.

**근거 자료**

- [docs/SHARED_CHECKLIST_STATUS.md](../docs/SHARED_CHECKLIST_STATUS.md)
- [shared_backend/README.md](../shared_backend/README.md)
- [shared_backend/firestore.rules](../shared_backend/firestore.rules)
- [lib/features/shared_checklists/spark_transactions.dart](../lib/features/shared_checklists/spark_transactions.dart)
- [lib/features/travel_tools/checklist_share.dart](../lib/features/travel_tools/checklist_share.dart)

## 09. 운영에서 확인한 범위와 모의 시험을 구분했다

실제 서버에서 확인한 항목은 접근 권한과 연결이다. 동행자 두 명의 초대 수락과 동시 변경은 격리한 Firebase 환경에서 시험했다. 서로 다른 실행의 통과 수는 합산하지 않았다.

| 시험 대상 | 환경과 결과 | 확인한 범위 |
|---|---|---|
| 기존 전체 회귀 | Spark 전환 전 Flutter 전체 901건 통과 | 개인 여행, 두 단계 점검, 사진과 기록 등 기존 동작을 검사했다. 이후 바뀐 공유 규칙은 아래 시험으로 확인했다. |
| Spark 전환 후 | 관련 108건 순차 통과, 정적 분석 이상 없음 | 사진과 AI 전송 경계, 날씨, 대화, 공유 및 사본을 검사했다. 병렬 실행에서 시간 초과한 검사 2건은 순차 실행에서 통과했다. |
| 계정 분리 | 로컬 Android 인증 및 SQLite 시험 3건 통과 | 계정별 데이터 분리, 비밀번호 재설정 후 사용자 식별값과 사진 보존, 재전송 제어를 확인했다. |
| 공유 규칙 | 로컬 Firebase 최종 7건 통과 | 초대 만료, 동시 수락과 재사용 거부, 인원과 발행 한도, 접근 차단, 웹 안내와 Android 서명 연결을 검사했다. |
| 공동 체크 | 격리 Android 앱과 로컬 Firebase의 두 계정 통합 시험 통과 | 초대와 참여, 양방향 출발 및 복귀 체크, 충돌과 재시도, 참여자 제거와 재가입, 공유 종료를 확인했다. |
| 운영 접근 제어 | 로그인한 앱에서 목록 응답 확인, 비로그인 요청 3종 거부 | 목록, 초대, 사용자별 색인에 대한 비로그인 읽기는 모두 HTTP 403이었다. 무효 초대로 참여할 수 없었다. |
| 초대 링크 | 운영 파일 4개 HTTP 200, Android 도메인 검증 성공 | 배포 규칙과 파일을 로컬 원본과 대조했다. 별도 기기에서 릴리스 앱이 종료된 상태로 시험 주소를 열어 로그인 화면에 도달했다. |

### 직접 설치용 인증 변경과 남은 검증

사진 분석과 도우미 연결 실패가 보고된 뒤 현재 APK의 SHA-256 서명을 등록하고 Play Integrity API를 켰다. 스토어 밖에서 설치한 앱도 허용하되 기기 무결성을 요구하며 AI용 App Check 강제 적용을 유지했다. 운영 설정을 다시 읽고 합성 응답 검사 56건을 통과했다.

> 인증 설정 확인과 실물 휴대폰의 인증 성공은 구분한다. 이 검사에서는 실제 AI 요청을 보내지 않았다. 두 실물 휴대폰에서 유효한 초대를 통한 동기화도 검증이 남아 있다.

**근거 자료**

- `outputs/chaenggyeotshot-final-review/tests.txt`
- `work/spark/verified-tests.log`
- `work/spark/android.log`
- `work/spark-live/local-final.log`
- `work/spark-live/live-checks.json`

## 10. 개인용 배포 기준과 다음 검증 순서

2026년 12월 14일 서울 리전에 Firestore 기본 DB를 만들고 보안 규칙과 초대 웹페이지를 배포했다. 당시 Spark 무료 할당이 활성화돼 있었고 프로젝트에 결제 계정이 연결되지 않았다.

| 확인 항목 | 현재 기준 |
|---|---|
| Android 설치 파일 | chaenggyeotshot-spark-release.apk   /   1.0.0+1<br>패키지 com.example.chaenggyeotshot |
| 실행 설정 | 휴대폰용 빌드에서 비상업용 날씨, AI와 실시간 공유를 켰다. 기본 릴리스와 설정이 다르며, 기능 활성화만으로 앱 인증이 보장되지는 않는다. |
| 운영 환경 | chaenggyeotshot 프로젝트의 Firestore Native Standard 기본 DB, 서울 asia-northeast3. Firebase Hosting이 초대 안내와 앱 연결 파일을 제공한다. |
| 업데이트 | 기존 개인용 인증서로 서명했다. 앱을 삭제하지 않고 업데이트한 뒤 같은 계정으로 로그인한다. 서명 충돌이 생기면 설치를 중단하고 기존 설치본을 확인한다. |

### 공개 배포 전 확인할 세 가지

1. **공동 점검**  서로 다른 두 계정이 유효한 초대로 참여한다. A의 출발 체크와 B의 복귀 체크가 상대 화면에 반영되고, 재사용과 추방 후 접근이 거부되는지 확인한다.
2. **AI 연결**  현재 개인용 APK로 기기 무결성 검사를 통과하고 App Check 토큰을 받는지 확인한다. 이후 별도 승인을 받아 사진 분석과 여행 도우미에서 실제 응답이 오는지 각각 검증한다.
3. **운영 준비**  스토어용 앱 서명과 도메인 연결, 개인정보 고지와 사진 보존 정책을 검토한다. 공유 사용량과 무료 한도에 도달했을 때의 동작도 확인한다.

### 검증 자료를 찾는 방법

저장소의 [동행자 공유 검증 기록](SHARED_CHECKLIST_STATUS.md)에서 운영 반영 이력을 확인할 수 있다. 아래 파일명과 해시는 같은 날 제작한 빌드를 구분하기 위한 값이다. 개인 기기용 APK는 저장소에 포함하지 않는다.

| 개인용 빌드 | APK SHA-256 |
| --- | --- |
| 실시간 공유 적용 · `chaenggyeotshot-spark-release.apk` | `561343e9196568afaa6d4b9dc09b5dbdf403a34394dc1e022e804950197a6117` |
| 도우미 질문 바로 전송 · `chaenggyeotshot-chat-release.apk` | `77122aa4d0f89484129e1dc19f164187c90baa8e1f2665a355fdbe40d018d48d` |

**근거 자료**

- [tool/build_phone.ps1](../tool/build_phone.ps1)
- `outputs/chaenggyeotshot-phone-checks.txt`
- `work/spark-live/status.json`
- [shared_backend/public/.well-known/assetlinks.json](../shared_backend/public/.well-known/assetlinks.json)
- [docs/FIREBASE_AI_SETUP.md](../docs/FIREBASE_AI_SETUP.md)

## 부록 A. 구현을 확인할 때 먼저 볼 파일

| 관심사 | 연결 지점 |
|---|---|
| 앱 시작과 로그인 | [실행 설정](../lib/bootstrap.dart)에서 앱 초기화, 인증, 기능 활성화, 개인 저장소와 공유 저장소의 생성 조건을 확인한다. |
| 여행과 직접 체크 | [물품 모델](../lib/features/trips/trip_models.dart)의 isTargetFor와 isCheckedFor가 단계별 대상과 완료 여부를 결정한다. [점검 제어](../lib/features/trips/trip_detail_controller.dart)와 [저장](../lib/features/trips/trip_repository.dart)을 함께 확인한다. |
| 사진 후보 검토 | [요청 제어](../lib/features/open_items/open_coordinator.dart), [응답 형식](../lib/features/open_items/open_models.dart), [저장](../lib/features/open_items/open_store.dart)에서 요청 세대와 후보 확정 경계를 확인한다. |
| 기록과 파일 | [기록 사본](../lib/features/records/record_evidence_store.dart)과 [저장소 상태](../lib/features/storage/storage_health.dart)를 구분한다. 현재 파일 읽기 실패는 저장 당시 판정을 변경하지 않는다. |
| 실시간 공동 목록 | [구독](../lib/features/shared_checklists/firebase_shared_gateway.dart), [트랜잭션](../lib/features/shared_checklists/spark_transactions.dart), [서버 검증](../shared_backend/firestore.rules)을 함께 변경하고 시험한다. |
| 앱 연결 | [Android 매니페스트](../android/app/src/main/AndroidManifest.xml), [인증서 연결 파일](../shared_backend/public/.well-known/assetlinks.json), [초대 페이지](../shared_backend/public/invite/index.html)를 대조한다. |

## 부록 B. 재현 가능한 검증 절차

아래는 저장소 루트에서 실행할 수 있는 예시다. 문서 작성 시 기존 실행 결과를 대조했으며 검사 전체를 새로 실행하지 않았다. 합성 데이터와 별도 시험 기기를 사용하고 운영 계정이나 실사진을 넣지 않는다.

~~~powershell
flutter analyze
flutter test --no-pub --concurrency=1 test/shared_checklist_pages_test.dart test/shared_workspace_preservation_test.dart test/open_analysis_flow_test.dart test/travel_assistant_test.dart
./shared_backend/run_emulators.ps1 -Test
~~~

Node.js, Firebase CLI, Java 및 테스트 패키지 등 실행 조건은 [공유 검증 안내](../shared_backend/README.md)에 있다. Android 통합 검사는 개인 자료가 없는 별도 에뮬레이터에서만 실행한다. 대표 사례는 [두 계정 공동 점검](../integration_test/spark_sharing_test.dart)이다. 위 명령은 전체 901건 및 별도 108건의 실행 명령과 범위가 다르다. 검증 당시 로컬 파일의 경로는 재현을 위한 참고 정보다. 저장소에는 일부 합성 화면만 포함한다.

## 부록 C. 운영 확인 시 주의사항

- 회원 인증은 계정을, App Check는 요청을 보낸 앱을 확인한다. [Firebase AI Logic의 App Check](https://firebase.google.com/docs/ai-logic/app-check)와 [Android 배포 경로별 권장 설정](https://firebase.google.com/docs/app-check/android/play-integrity-provider)을 참고한다. 초대 링크의 도메인 연결 성공만으로 AI 인증까지 보장할 수 없다.
- 별도 결제 계정이 없고 서울 기본 DB에 무료 할당이 적용된 상태를 확인했다. 운영 전에는 [Firebase 요금제](https://firebase.google.com/docs/projects/billing/firebase-pricing-plans)와 [Firestore 사용량 한도](https://firebase.google.com/docs/firestore/quotas)를 다시 확인한다. 8명과 100개는 앱이 정한 공유 목록 제한이다.
- 실제 공유 확인 시 A와 B는 서로 다른 계정을 사용한다. A가 시험용 공유 목록을 발행하고 B가 참여한 뒤 양방향 체크, 초대 재사용 차단, 권한 회수를 차례로 확인한다. 개인 여행의 항목, 체크, 메모와 사진이 바뀌지 않았는지도 살핀다.
- 운영 프로젝트에서 사용한 규칙 파일의 SHA-256은 `6d96c78a1c98fff46c567c371b1cb8f1711572ef7985b54dd4d5be8a2f53cafe`다. 릴리스 식별값은 [배포 기록](SHARED_CHECKLIST_STATUS.md)에 있다.

## 부록 D. 12월 14일 AI 연결 장애의 초기 진단

1. **사용자 증상** — 휴대폰에서 사진 분석과 여행 도우미가 모두 응답하지 않았다. 두 기능은 [동일한 Firebase 연결 모듈](../lib/features/analysis/firebase_analysis_gateway.dart)을 사용한다.
2. **프로젝트 상태** — AI Logic 및 Gemini Developer API가 활성화돼 있고 [AI Logic의 App Check 적용 상태](https://firebase.google.com/docs/reference/appcheck/rest/v1/projects.services/patch)는 강제 적용이다. 앱 패키지와 Firebase 등록은 일치했다. 초기 조회에서 Android 인증서 지문 목록은 비어 있었고, Play Integrity는 직접 설치 앱의 미인식 버전을 허용하도록 설정돼 있지 않았다.
3. **서버 집계** — 한국 시간 오전 6시 18분경 조회한 직전 2시간의 집계에 Play Integrity 토큰 교환 실패(HTTP 400)가 한 건 있었다. 이때 Firebase AI Logic의 요청 건수 자료는 반환되지 않았다. 기기별 오류나 개인의 전송 내용을 조회한 기록은 아니다. 수집 지연이 있을 수 있으며 이 집계만으로 특정 기기의 원인을 확정할 수 없다.
4. **운영 반영** — 같은 날 기존 APK의 서명 인증서 SHA-256 지문 1개를 등록하고, 비활성화됐던 [Google Play Integrity API](https://developer.android.com/google/play/integrity/setup)를 활성화했다. 직접 설치한 앱의 미인식 버전을 허용하되 기기 무결성 등급 MEETS_DEVICE_INTEGRITY를 요구한다. Play 라이선스 요구는 꺼진 상태, AI App Check는 강제 적용, 토큰 유효시간은 3,600초로 유지했다.
5. **검증 범위** — 운영 서버 설정을 다시 조회하고 APK와 대조했다. 결제 계정 연결 없이 기존 Spark 상태가 유지됐다. 사진 분석, 도우미 및 대화 저장 관련 합성 시험 56건을 별도로 통과했다. 실물 휴대폰이 연결되지 않아 해당 기기의 토큰 발급과 실제 AI 응답은 확인하지 않았다. 앱 코드나 기존 사용자 자료를 바꾸지 않았다. `outputs/chaenggyeotshot-phone-checks.txt`
