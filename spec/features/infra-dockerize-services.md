# 서비스 컨테이너화 (Dockerfile + compose)
- 서비스: auth, place, recommend / 관련 일차: 인프라

## 목적
`docker compose`로 인프라와 앱 서비스를 한 번에 띄울 수 있게 서비스별 Dockerfile을 둔다.

## 동작
- 서비스 폴더마다 `Dockerfile`과 `.dockerignore`를 둔다. 빌드 컨텍스트는 각 서비스 폴더.
- **auth**: `python:3.12-slim` + uv 멀티스테이지. `uv sync --frozen --no-dev`로 의존성 설치 후 `app/`, `migrations/`, `alembic.ini` 복사. 기동 시 `alembic upgrade head` 후 `uvicorn app.main:app --host 0.0.0.0 --port 8000`.
- **place**: 멀티스테이지. 빌드는 `eclipse-temurin:25-jdk`에서 `./gradlew bootJar -x test`, 실행은 `eclipse-temurin:25-jre`에서 `java -jar`. 포트 8080. (Flyway가 기동 시 마이그레이션)
- **recommend**: `app/main.py`가 아직 없으므로 **이번 범위에서 Dockerfile을 만들지 않는다.** 진입점이 생기는 기능에서 auth와 같은 패턴으로 추가한다.
- 컨테이너는 비root 사용자로 실행한다.
- `docker-compose.yml`에 `auth`, `place`를 `profiles: ["app"]`로 추가한다. 기본 `up -d`는 지금처럼 postgres/redis만 띄우고, `--profile app`일 때 앱도 뜬다 (로컬 `uv run`/`bootRun` 개발 흐름 유지).
  - 환경변수: auth `AUTH_DATABASE_URL=postgresql+asyncpg://…@postgres:5432/auth`, place `PLACE_DB_URL=jdbc:postgresql://postgres:5432/place`, 계정은 `.env.dev`의 `POSTGRES_*`.
  - `depends_on: postgres: condition: service_healthy`.
  - 포트: auth 8000, place 8080 (호스트 노출).
- auth JWT 개인키(`.keys/`는 gitignore)는 이미지에 넣지 않고 볼륨으로 마운트한다 (`./seoul_restaurant_recsys_auth/.keys:/app/.keys:ro`).

## 인수 조건
- [x] Given `.dockerignore` 적용 When auth 이미지 빌드 Then 성공하고 `.venv`, `.keys`, `tests`가 이미지에 없다
- [x] Given postgres healthy When `docker compose --profile app up -d` Then auth가 마이그레이션 후 기동하고 `GET :8000/docs`가 200
- [x] Given 같은 조건 Then place가 기동하고 `GET :8080/v3/api-docs`가 200
- [x] Given profile 없이 `up -d` Then postgres/redis만 뜬다
- [x] Then 두 컨테이너의 프로세스가 root가 아니다

## 비범위
recommend Dockerfile, 운영용 compose, 이미지 레지스트리 push/CI 빌드, gateway, Kafka.

## 결정 사항
- profile 방식: 앱을 항상 띄우면 개발 중 코드 변경마다 재빌드가 필요하다. 인프라만 기본으로 두고 통합 확인 때만 `--profile app`.
- 마이그레이션을 auth 컨테이너 기동 시 실행: 별도 job 서비스는 MVP에 과하다. 인스턴스를 1개로 두는 동안은 문제 없다.
- 키는 볼륨 마운트: 비밀값은 커밋/이미지에 포함하지 않는다 (CLAUDE.md 9번).
- 파일명 `docker-compose.yml` (`.dev` 제거): 운영에서도 포트 구성이 같아 dev/prod를 파일명으로 나눌 이유가 없다. 환경 차이는 `--env-file`(`.env.dev` 등)로 구분한다.
