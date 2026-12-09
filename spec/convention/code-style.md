# 코드 스타일

## Python (auth, rc)
- Python 3.12, 패키지 관리 `uv`. 레이아웃은 `app/` (라이브러리 빌드 없음)
- 포맷/린트: `ruff format`, `ruff check` (커밋 전에 실행)
- 테스트: `pytest`, 파일은 `tests/` 아래 `test_*.py`
- 타입 힌트 필수, 설정은 `pydantic-settings`로 환경변수에서 읽는다
- `app/` 구조는 [architecture.md](architecture.md)를 따른다
- CPU 연산(점수 계산)은 `async def` 안에서 돌리지 않는다 (`def` 엔드포인트 또는 워커)

## Kotlin (place)
- Kotlin 2.3, Spring Boot 4.1, Java 25 toolchain
- 패키지 구조는 [architecture.md](architecture.md)를 따른다
- 컨트롤러는 DTO만 주고받고 엔티티를 직접 노출하지 않는다
- Lombok은 쓰지 않는다 (코틀린 data class 사용)
- 테스트: JUnit 5, DB가 필요한 테스트는 Testcontainers(PostGIS)

## 공통
- 비밀값(키, 비밀번호)은 코드와 저장소에 넣지 않는다. `.env.*`와 환경변수로 주입
- 주석은 "왜"만 적는다. 이름으로 설명되는 "무엇"은 적지 않는다
- 테스트가 없는 로직 추가 금지가 기본. 평가/추천 로직은 특히 테스트를 먼저 쓴다

## Swift (`front/`, 2026-12-09)
- SwiftUI. 화면(View)은 상태 모델(`@Observable`)만 보고, 네트워크·Keychain·지도 SDK는 프로토콜 뒤에 둔다 (헥사고날 축소판, [front-ios-mvp](../features/front-ios-mvp.md) "계층")
- 순수 로직(좌표·bbox, 응답 디코딩, 오류 분류, 표시 형식)은 `front/Packages/TastileCore`에 두고 UIKit·SwiftUI·NMapsMap을 import하지 않는다. 테스트는 XCTest, 시뮬레이터 없이 `swift test`
- 비밀값(네이버 키)은 `Secrets.xcconfig`(gitignore)로만. `.xcodeproj`는 커밋하지 않고 `project.yml`에서 생성한다
- 빌드는 `DEVELOPER_DIR=/Applications/Xcode-27.1.0.app/Contents/Developer`처럼 Xcode를 지정해 실행할 수 있다 (`xcode-select`가 Command Line Tools일 때)
