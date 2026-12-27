# Tastile (seoul_restaurant_recsys)

지도 화면 기준 서울 음식점 개인화 추천. 폴리글랏 MSA 모노리포. 1주일 MVP + 포트폴리오.

| 서비스 | 폴더 | 스택 |
|---|---|---|
| auth | `seoul_restaurant_recsys_auth` | Python 3.12, FastAPI |
| place | `seoul_restaurant_recsys_place` | Kotlin 2.3, Spring Boot 4.1, Java 25, PostGIS |
| recommend | `seoul_restaurant_recsys_rc` | Python 3.12, FastAPI, implicit(ALS), Redis |
| iOS 앱 | `front` | Swift, SwiftUI, 네이버 지도 iOS SDK, XcodeGen (테스트는 로컬 `front/scripts/test.sh`만) |

문서에서는 짧은 서비스명(auth, place, recommend)을 쓰고, 경로를 다룰 때는 위 폴더명을 쓴다.

## 작업 원칙
1. **SDD**: 기능 구현 전에 `spec/features/<서비스>-<기능>.md`(동작, API, 인수 조건)를 먼저 쓰고 합의한 뒤 구현한다. 인수 조건이 곧 테스트 목록이다.
2. 작업 전에 `spec/plan/seoul-restaurant-recsys-plan.md`와 `spec/convention/*`을 읽는다. 스펙이 기준이다.
3. 스펙과 다르게 구현해야 하면 코드보다 먼저 스펙을 고치고 이유를 적는다.
4. **TDD**: 실패하는 테스트를 먼저 쓰고 확인한 뒤 구현한다. 테스트 없는 로직 추가 금지.
5. **헥사고날** (`spec/convention/architecture.md`): domain은 프레임워크를 import하지 않고, adapter끼리 직접 호출하지 않는다.
6. **Git Flow + Conventional Commits** (`spec/convention/git.md`): `main`, `develop`에 직접 커밋하지 않는다. 브랜치는 `feature/<서비스>-<내용>`.
7. 서비스 간 계약은 `contracts/`(OpenAPI yml)가 기준이다. 계약을 먼저 바꾸고 양쪽을 맞춘다.
8. 영속성: 기본은 ORM, PostGIS/집계/대량 처리처럼 쿼리가 핵심인 곳은 SQL 직접 (`spec/convention/persistence.md`). 선택은 항상 port 뒤에 숨긴다.
9. 비밀값은 커밋하지 않는다 (`.env.*`는 무시, 견본 `.env.example`과 `.env.prod.example`만 추적).
10. 요청받지 않은 기능, 추상화, 빈 계층 클래스를 만들지 않는다. 이벤트 전달은 Redis Streams(2026-12-09, `spec/features/infra-redis-streams-events.md`, 6일차 Kafka에서 메모리 예산 때문에 전환). DB 마이그레이션 도구는 결정됨(place Flyway, auth/recommend Alembic). rc 테이블(`interaction`, `model_run`)의 정본은 rc Alembic이고, `data/`의 `schema.sql`은 평가용 `sim.*`만 만든다.

## 명령
```bash
# 인프라 (PostgreSQL+PostGIS, Redis)
docker compose --env-file .env.dev up -d

```
- Python 서비스는 uv(`uv run pytest`, ruff), place는 Gradle. place와 DB 통합 테스트는 Docker 필요 (Testcontainers)

## 구조 메모
- DB는 서비스별 데이터베이스(`auth`, `place`, `rc`)로 분리 (Postgres 인스턴스 1개, 개발용 계정 `postgres/postgres` 공통). 다른 서비스 DB를 직접 조회하지 않는다. 예외: `data/` 오프라인 도구는 시드/평가 데이터 생성을 위해 `place` DB를 읽기 전용으로 조회할 수 있다 (`spec/features/data-sim-load.md`). 시연용 샘플 콘텐츠 도구(`data/sample_content`)는 `auth`·`place`에 가짜 사용자(`is_synthetic`)와 그 리스트를 쓰고 지울 수 있다 (`spec/features/data-sample-content.md`).
