# place 웹 어댑터 폴더 나누기

- 서비스: place (그리고 저장소 루트 `.gitattributes`)
- 상태: 사용자 결정 (2026-12-15 구조 합의, 같은 날 작업 지시)
- 종류: 리팩터링. API 동작, 응답 필드, 상태 코드, 로그 내용은 바뀌지 않는다

## 목적
`adapter/in/web` 한 폴더에 컨트롤러, 요청·응답 DTO, 공통 코드가 섞여 있다. 새 API를 추가하기 전에 역할별로 나눈다.

## 구조
기준 패키지 `com.example.seoul_restaurant_recsys_place.adapter.in.web`:

| 패키지 | 내용 |
|---|---|
| `controller` | `BookmarkController`, `FoodPreferenceController`, `LocationSearchController`, `PlaceController`, `PlaceRecommendController`, `ReviewController`, `ReviewTagController`, `TileController` |
| `dto.request` | `PreferenceRequest` |
| `dto.response` | `BookmarkResponse`, `FoodTypesResponse`(와 `FoodTypeGroupResponse`, `FoodTypeResponse`), `PreferenceResponse`, `LocationSearchResponse`(와 `LocationResponse`), `PlaceListResponse`, `PlaceResponse`, `PlaceRecommendResponse`, `ReviewResponse`, `ReviewTagListResponse`(와 `ReviewTagResponse`), `TileResponse` |
| `common` | `ApiResponse`(와 `ErrorResult`), `ApiExceptionHandler`, `RequestIdFilter`(와 같은 파일의 로그 판정 함수), `RequestParsing` |

- 컨트롤러 파일에는 DTO를 두지 않는다. 지금 `BookmarkController.kt`, `ReviewTagController.kt`, `TileController.kt`에 있는 응답 DTO를 `dto.response`로 뺀다.
- `PreferenceRequest`는 `FoodPreferenceResponse.kt`에서 `dto.request`로 뺀다.
- 함께 쓰이는 작은 DTO(목록과 항목)는 한 파일에 둬도 된다.
- 파일은 `git mv`로 옮겨 이력을 유지한다. 클래스 이름은 바꾸지 않는다.
- 테스트도 대상과 같은 패키지로 옮긴다. 여러 컨트롤러를 지나는 통합 테스트는 `adapter.in.web`에 그대로 둬도 된다.

## `.gitattributes`
Windows(`core.autocrlf=true`)에서 체크아웃하면 컨테이너에 들어가는 스크립트가 CRLF로 바뀌어 gateway와 web이 뜨지 않는다. 저장소 루트에 `.gitattributes`를 추가해 `*.sh`와 `*.tmpl`을 `text eol=lf`로 고정한다. 다른 확장자 규칙은 넣지 않는다.

## 범위 밖
- `adapter/out`의 DTO, 기능별 폴더 구조, OpenAPI 계약, OpenAPI Generator, ArchUnit
- 동작 변경, 이름 변경, 다른 리팩터링

## 인수 조건
- [ ] Given 바뀐 코드 When `adapter/in/web` 바로 아래의 main 소스를 보면 Then `.kt` 파일이 없고, 위 표의 패키지에만 있다
- [ ] Given `controller` 패키지 When 최상위 선언을 보면 Then `*Request`, `*Response` 클래스가 없다
- [ ] Given 바뀐 코드 When `./gradlew test`를 실행하면 Then 모두 통과하고 테스트 수가 변경 전(`develop` 00903a7)과 같다
- [ ] Given 테스트 diff When 검토하면 Then 패키지·import 줄과 파일 위치만 바뀌었고 검증 내용은 그대로다
- [ ] Given main diff When 검토하면 Then 파일 위치, 패키지·import 줄, 선언 이동만 있고 로직 변경이 없다
- [ ] Given 저장소 When `git check-attr eol -- gateway/render.sh gateway/kong.yml.tmpl web/docker-entrypoint.d/40-config.sh`를 실행하면 Then 세 파일 모두 `lf`다
