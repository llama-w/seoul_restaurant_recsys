# Tastile — 서울 음식점 개인화 추천

지도 화면(bbox) 안의 서울 음식점을 유저 취향 순으로 추천하는 폴리글랏 MSA 백엔드.
취향(taste) 기반 추천과 지도 타일(tile) 단위 캐싱에서 이름을 땄습니다. 1주일 MVP로 만들고 포트폴리오로 정리합니다.

> **상태: init 단계.** 구조, 기획서, 규약을 정리했고 기능은 구현 전입니다.

## 서비스
| 서비스 | 폴더 | 스택 | 역할 |
|---|---|---|---|
| auth | `seoul_restaurant_recsys_auth` | Python, FastAPI | 가입, 로그인, JWT 발급 |
| place | `seoul_restaurant_recsys_place` | Kotlin, Spring Boot 4.1, PostGIS | 음식점 조회, 화면 기준 공간 검색, 리뷰 |
| recommend | `seoul_restaurant_recsys_rc` | Python, FastAPI, implicit(ALS), Redis | 후보 재정렬, 벡터 학습/갱신 |
| gateway | `gateway/` | Kong (예정) | 라우팅, JWT 검증 |

추천은 2단계입니다. place가 bbox로 후보를 검색하고(PostGIS), recommend가 유저 벡터와의 내적으로 재정렬합니다.
신규 유저와 recommend 장애 시에는 인기순으로 폴백합니다.

## 개발 방식
- **스펙 주도(SDD)**: 기능마다 `spec/features/`에 스펙과 인수 조건을 먼저 작성
- **테스트 주도(TDD)**: 인수 조건을 테스트로 바꾸고 구현
- **헥사고날 아키텍처**: 도메인과 프레임워크/DB/외부 서비스를 분리
- **Git Flow**, Conventional Commits
- **API 계약**: OpenAPI yml 통일 (`contracts/`)
- **AI 활용**: 스펙과 설계 결정은 직접 작성/검토하고, 구현은 AI와 TDD로 진행합니다. 규칙은 [CLAUDE.md](CLAUDE.md)에 있습니다.

## 문서
- [기획서](spec/plan/seoul-restaurant-recsys-plan.md)
- [규약](spec/convention/README.md): Git, API, 아키텍처, 코드 스타일
- [기능 스펙](spec/features/README.md)

## 로컬 실행
필요: Docker, [uv](https://docs.astral.sh/uv/), JDK 25

```bash
cp .env.example .env.dev
docker compose -f docker-compose.dev.yml --env-file .env.dev up -d   # PostgreSQL(PostGIS), Redis

cd seoul_restaurant_recsys_auth && uv sync && uv run pytest          # auth
cd seoul_restaurant_recsys_rc && uv sync && uv run pytest            # recommend
cd seoul_restaurant_recsys_place && ./gradlew build                  # place (Docker 필요)
```

## 리포 구조
```
spec/{plan, convention, features}   기획서, 규약, 기능 스펙
contracts/                          OpenAPI, 이벤트 스키마
infra/postgres/init.sql             서비스별 DB(auth, place, rc) 생성, PostGIS 확장
data/                               음식점 적재, 합성 데이터 생성기
loadtest/                           k6
docker-compose.dev.yml
```
