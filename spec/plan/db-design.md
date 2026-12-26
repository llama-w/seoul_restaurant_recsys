# DB 설계

기획서 4~7절을 구현 가능한 테이블 정의로 풀어 쓴 문서. DDL은 마이그레이션 파일(Flyway, Alembic)에서 작성한다.

## 원칙
- PostgreSQL 17 인스턴스 1개, 서비스별 데이터베이스 분리: `auth`, `place`, `rc` (개발용 계정은 `postgres/postgres` 공통)
- DB가 다르므로 조인과 FK가 구조적으로 불가능. 다른 서비스의 ID(`user_id`, `restaurant_id`)는 값으로만 보관
- PostGIS 확장은 `place` DB에만 설치
- 예외: `data/` 오프라인 도구(서비스 런타임이 아님)는 `place` DB를 읽기 전용으로 조회할 수 있다 ([data-sim-load](../features/data-sim-load.md))
- 인스턴스 분리가 필요해지면 각 서비스의 접속 URL만 바꾼다 (서비스는 자기 DB URL만 안다)
- ID는 `bigint identity`, 시간은 `timestamptz`(UTC), 이름은 `snake_case`
- 음식점 원본에 의존하지 않는다 (소스 독립): `source`, `source_id`, `raw_category`로 출처를 남기고, 업종 매핑은 적재 단계에서 처리

## place (DB: `place`)

### category (업종 대분류, 고정 11개: 한식, 중식, 일식, 양식, 분식, 치킨, 패스트푸드, 카페/디저트, 주점, 아시안, 기타)
| 컬럼 | 타입 | 비고 |
|---|---|---|
| code | varchar PK | `KOREAN`, `CHINESE`, `CAFE`, `PUB` 등 |
| name | varchar NOT NULL | 한식, 중식 등 |

### restaurant (기준 데이터, 거의 변하지 않음)
| 컬럼 | 타입 | 비고 |
|---|---|---|
| id | bigint PK | |
| source, source_id | varchar NOT NULL | `(source, source_id)` UNIQUE |
| name | varchar NOT NULL | |
| category_code | varchar FK → category | 적재 때 매핑한 대분류 |
| raw_category | varchar | 원본 업종 코드. 매핑 검증용 |
| road_address, jibun_address | varchar | |
| geom | geometry(Point, 4326) NOT NULL | 경도, 위도 순서 |
| is_active | boolean NOT NULL | 폐업이면 false |
| created_at, updated_at | timestamptz | |

인덱스: `geom` GiST, `(category_code)`

### restaurant_stat (파생 통계, review에서 재계산 가능)
| 컬럼 | 타입 | 비고 |
|---|---|---|
| restaurant_id | bigint PK, FK → restaurant | |
| review_count | int NOT NULL | 인기순·추천 후보 선택 기준, 평판(`평균 별점 ÷ 5 × 리뷰 수 ÷ (리뷰 수 + 5)`) |
| rating_avg | numeric(3,2) | |
| updated_at | timestamptz | |

인덱스: `(review_count desc)`
분리 이유: 리뷰마다 갱신되는 값을 좌표가 든 넓은 행과 분리해 갱신 비용을 줄이고, 깨져도 재집계로 복구한다.

### review (방문 일기, [place-visit-diary](../features/place-visit-diary.md), [front-visit-diary](../features/front-visit-diary.md))
| 컬럼 | 타입 | 비고 |
|---|---|---|
| id | bigint PK | |
| restaurant_id | bigint FK → restaurant | |
| user_id | bigint NOT NULL | FK 없음 (auth 소유) |
| rating | smallint NOT NULL | CHECK 1~5 |
| content | text NULL | |
| visited_on | date NOT NULL | 간 날짜 (V12). 기존 행은 작성일(서울)로 채웠다 |
| created_at | timestamptz | |

한 가게에 일기를 여러 편 쓸 수 있다 (V12에서 `(user_id, restaurant_id)` UNIQUE를 지웠다). 일기는 항상 비공개다 (V13에서 `visibility`를 지웠다).
인덱스: `(restaurant_id)`, `(user_id, restaurant_id, visited_on DESC, id DESC)`, `(user_id, visited_on DESC, id DESC)`
- 한 사람의 그 가게 "최근 일기"는 `visited_on DESC, id DESC`의 첫 행이다. 가게 평균, 취향 점수, 추천 이벤트는 이 행의 별점을 쓴다.
- 추천(engine=taste)은 매 요청 그 유저의 일기를 `restaurant`(PK)와 붙여 읽는다(소분류·별점). `(user_id, restaurant_id, ...)` 인덱스로 찾는다.

### user_food_preference (12일차, [user-onboarding](../features/user-onboarding.md))
| 컬럼 | 타입 | 비고 |
|---|---|---|
| user_id | bigint PK | FK 없음 (auth 소유) |
| likes | text[] NOT NULL DEFAULT '{}' | 최애 음식 앱용 코드(예: `SUSHI`), 0~3개 |
| dislikes | text[] NOT NULL DEFAULT '{}' | 싫은 음식, 0~3개. 추천 후보에서 그 소분류(`raw_category`)를 뺀다 |
| updated_at | timestamptz NOT NULL | |

행이 있으면 온보딩을 마친 것이다(`onboarded`). 음식 코드 → 소분류코드 매핑은 place 코드(`FoodCatalog`)가 정본이다.

### bookmark ([place-bookmarks](../features/place-bookmarks.md))
| 컬럼 | 타입 | 비고 |
|---|---|---|
| user_id | bigint PK | FK 없음 (auth 소유) |
| restaurant_id | bigint PK, FK → restaurant | 문 닫은 가게의 행도 남기고 목록에서만 뺀다 |
| created_at | timestamptz NOT NULL DEFAULT now() | 최근 저장 순 인덱스 `(user_id, created_at DESC)` |

한 사람 최대 500곳(유저별 advisory lock).

### bookmark_folder ([place-bookmark-folders](../features/place-bookmark-folders.md))
| 컬럼 | 타입 | 비고 |
|---|---|---|
| id | bigint PK | |
| user_id | bigint NOT NULL | FK 없음 (auth 소유) |
| name | varchar(20) NOT NULL | `(user_id, name)` UNIQUE |
| emoji | varchar(16) NOT NULL DEFAULT '📁' | 그림 문자 하나 |
| visibility | varchar(10) NOT NULL DEFAULT 'PRIVATE' | CHECK `PRIVATE`, `PUBLIC` |
| created_at, updated_at | timestamptz NOT NULL DEFAULT now() | 목록은 `updated_at` 최근 순 |

한 사람 최대 50개(유저별 advisory lock).

### bookmark_folder_item
| 컬럼 | 타입 | 비고 |
|---|---|---|
| folder_id | bigint PK, FK → bookmark_folder | 폴더를 지우면 함께 지운다(CASCADE) |
| restaurant_id | bigint PK, FK → restaurant | 문 닫은 가게의 행도 남기고 목록에서만 뺀다 |
| created_at | timestamptz NOT NULL DEFAULT now() | 넣은 순 |

폴더 하나에 최대 500곳. 폴더에 넣으면 `bookmark`에도 넣고, 하트를 끄면 모든 폴더에서 뺀다.

### folder_like ([place-public-lists](../features/place-public-lists.md))
| 컬럼 | 타입 | 비고 |
|---|---|---|
| folder_id | bigint PK, FK → bookmark_folder | 폴더를 지우면 함께 지운다(CASCADE). 비공개로 바꾸면 남는다 |
| user_id | bigint PK | FK 없음 (auth 소유) |
| created_at | timestamptz NOT NULL DEFAULT now() | 인덱스 `idx_folder_like_created` (이번 주 TOP 10) |

좋아요 수는 저장하지 않고 센다.

### folder_report
| 컬럼 | 타입 | 비고 |
|---|---|---|
| folder_id | bigint PK, FK → bookmark_folder | 폴더를 지우면 함께 지운다(CASCADE) |
| user_id | bigint PK | FK 없음 (auth 소유) |
| reason | varchar(200) NULL | |
| created_at | timestamptz NOT NULL DEFAULT now() | |

3명이 신고한 폴더는 둘러보기와 프로필에서 숨긴다.

### deleted_user ([auth-account-deletion](../features/auth-account-deletion.md))
`user_id` PK, `deleted_at`. 탈퇴한 유저의 묘비. 남은 액세스 토큰으로 온 쓰기를 401로 거절한다. FK 없음 (auth 소유)

### 핵심 쿼리
- bbox 조회: `WHERE geom && ST_MakeEnvelope(minLng, minLat, maxLng, maxLat, 4326) AND is_active`
- 인기순: bbox 후보를 `restaurant_stat`과 `id`로 조인해 `review_count desc` (`/places`는 동률이면 `id`)
- 추천 후보(최대 5000): 같은 쿼리에서 `review_count` 동률을 화면 가운데에서 가까운 순(경도 차 × cos(가운데 위도), 위도 차의 제곱합)으로 고른다. 인덱스 없이 top-N 정렬이라 서울 전체 화면(약 15만 곳)에서 26 → 33ms (2026-12-11)

## auth (DB: `auth`)
### users
`id`, `email` UNIQUE NULL 허용, `password_hash` NULL 허용, `nickname` varchar(12) NOT NULL, `is_synthetic` boolean, `is_test` boolean NOT NULL DEFAULT false, `created_at`
- `is_test`([place-taste-recommend](../features/place-taste-recommend.md)): 이메일 도메인이 `example.com`, `test.local`, `tastile.local`이면 가입할 때 true(하위 도메인은 아님). 카카오 가입은 false. 기존 계정은 마이그레이션 `0004`가 같은 규칙으로 채웠다
- `nickname`(12일차, [user-onboarding](../features/user-onboarding.md)): 계정을 만들 때 서버가 자동으로 넣는다(`배고픈 고양이 27`, 겹치면 다시 뽑음). 기존 계정은 마이그레이션 `0003`이 채웠다. 유일 인덱스 `uq_users_nickname_lower (lower(nickname))`로 대소문자 무시 유일
- 합성 유저도 여기에 넣는다 (`password_hash = NULL`, `is_synthetic = true`). 실제/합성 유저가 하나의 ID 공간을 쓰므로 충돌이 없다.
- 카카오 유저는 `email`·`password_hash`가 모두 NULL이다 (11일차, [auth-kakao-login](../features/auth-kakao-login.md)). 이메일 로그인은 항상 실패한다.

### refresh_token
`id`, `user_id` FK → users, `token_hash`, `expires_at`, `revoked_at`
- 로그인(이메일·카카오)과 갱신 때 그 유저의 만료된 행(`expires_at <= now`)을 지운다 ([user-onboarding](../features/user-onboarding.md))

### user_identity (11일차, 카카오 로그인)
`id`, `user_id` FK → users (CASCADE), `provider`(`kakao`), `provider_user_id`(카카오 회원번호), `created_at`
- `(provider, provider_user_id)` 유일. 동시 첫 로그인도 이 제약으로 유저 1명

### oauth_attempt (11일차, 카카오 로그인 중간 상태)
`state_hash` PK, `challenge`, `login_code_hash` NULL 유일, `user_id` NULL FK → users (CASCADE), `expires_at`
- state·loginCode는 원문 대신 SHA-256 해시만. start 후 10분, loginCode 발급 후 60초. 만료 행은 start 때 지운다

### user_deletion_outbox ([auth-account-deletion](../features/auth-account-deletion.md))
`id`, `event_id` uuid UNIQUE, `user_id`(FK 없음), `request_id`, `occurred_at`, `published_at` NULL
- 계정 삭제와 같은 트랜잭션에서 넣고 릴레이가 스트림 `auth.user-deleted`로 발행한다. 부분 인덱스 `(id) WHERE published_at IS NULL`. 발행한 행도 지우지 않는다

## recommend (DB: `rc`)
### interaction (이벤트 저장소, 학습 입력)
| 컬럼 | 타입 | 비고 |
|---|---|---|
| id | bigint PK | |
| user_id, restaurant_id | bigint NOT NULL | FK 없음 |
| event_type | varchar NOT NULL | `REVIEW`, `VISIT`, `CLICK` |
| rating | smallint NULL | 리뷰일 때만 |
| occurred_at | timestamptz NOT NULL | |
| event_id | uuid NULL | 이벤트로 받은 행의 멱등성 키. 합성 행은 `NULL` (6일차 추가, [recommend-worker-review-events](../features/recommend-worker-review-events.md)) |

인덱스: `(user_id, occurred_at)`, `(occurred_at)` (시간순 80/20 분할용), `event_id` 유일
- place의 `review`와 별개: `review`는 place의 도메인 데이터, `interaction`은 recommend가 이벤트로 받아 쌓는 학습용 사본.

### deleted_user ([auth-account-deletion](../features/auth-account-deletion.md))
`user_id` PK, `deleted_at`. 탈퇴 뒤 도착한 리뷰 이벤트와 진행 중이던 학습이 데이터를 되살리지 않게 한다

### model_run (3일차는 rc `schema.sql`, 4일차에 Alembic으로 이관)
`id`, `trained_at`, `params` jsonb, `metrics` jsonb (precision@10, recall@10, NDCG@10 등 포트폴리오 수치 기록)
- 유저/음식점 벡터는 DB가 아니라 Redis에 저장한다.

## sim (`rc` DB의 `sim` 스키마, 합성 데이터 전용, 정본 DDL은 `data/sim_users/schema.sql`)
### persona (합성 유저 명부)
| 컬럼 | 타입 | 비고 |
|---|---|---|
| user_id | bigint PK | |
| category_pref | jsonb NOT NULL | `{"KOREAN": 0.31, ...}`, 모든 업종 코드를 키로 가짐 |
| price_tier | smallint NOT NULL | 1~3 |
| home_lng, home_lat, work_lng, work_lat | double precision NOT NULL | `rc`에는 PostGIS가 없어 숫자 컬럼 |
| distance_sensitivity | double precision NOT NULL | 0~1 |

### restaurant_ref (평가용 음식점 스냅샷)
| 컬럼 | 타입 | 비고 |
|---|---|---|
| restaurant_id | bigint PK | place의 `restaurant.id` 값 (FK 없음) |
| category_code | varchar NOT NULL | |
| lng, lat | double precision NOT NULL | |

- 합성 이벤트를 만들 때 쓴 활성 음식점 목록을 `data/` 적재 도구가 함께 넣는다. recommend 오프라인 평가가 `place` DB를 읽지 않고 좌표·업종을 얻기 위한 것 (서비스 경로에서는 쓰지 않음)

- 어떤 `user_id`가 합성인지는 번호가 아니라 이 명부에 있는지로 판단한다. 합성 이벤트 재적재와 정리(`--purge`: 명부 기준 `interaction` 삭제 후 `DROP SCHEMA sim CASCADE`)는 이 명부 기준으로만 동작한다 ([data-sim-load](../features/data-sim-load.md))
- 예외: 가짜 기록 일괄 정리 `python -m sim_users purge [--yes]`는 번호 기준이다. `interaction`의 `user_id >= 1000000` 전부와 `sim` 스키마를 지운다(실제 회원은 100만 미만). `--yes`가 없으면 개수만 보여 준다 ([place-taste-recommend](../features/place-taste-recommend.md))
- 평가 항목 "복원한 취향과 심어둔 취향의 일치도"의 정답지. 서비스 테이블(`public`)과 분리하려고 별도 스키마에 둔다.
- `rc`는 분석/평가 성격이라 `interaction`, `model_run`, `sim.persona`가 같은 DB에 모인다.

## 의도적으로 뺀 것
- 가격대, 영업시간: 원본(VWorld)에 있는지 불확실. 필요해지면 추가
- `interaction` 파티셔닝: 100만 유저 부하 테스트 때 판단
- 타일 캐시: Redis에서 처리

## 결정 사항
| 결정 | 이유 | 버린 대안 |
|---|---|---|
| 소스 독립 스키마 | 원본이 바뀌어도 스키마 유지 (소상공인 상가정보 ↔ 인허가 데이터 등) | 원본 컬럼 그대로 테이블화 |
| Flyway (place) | SQL 파일로 버전 관리, PostGIS 타입/GiST 인덱스를 직접 기술, Testcontainers에서도 동일하게 스키마 생성 | Hibernate ddl-auto, Liquibase |
| `restaurant_stat` 분리 | 갱신이 잦은 값과 기준 데이터 분리, 재집계로 복구 가능, 나중에 분리하는 비용이 더 큼 | `restaurant`에 비정규화 컬럼 |
| 합성 유저를 `auth.users`에 저장 | ID 공간 통일 | 합성 유저를 별도 ID 범위로 관리 |
| `review`와 `interaction` 분리 | 서비스 소유권(place vs recommend) 분리 | 하나의 테이블 공유 |

## 미정
- (결정됨) 마이그레이션 도구: place는 Flyway, auth/recommend는 Alembic. 의존성은 1일차 첫 마이그레이션과 함께 추가
- 원본 업종 → `category` 매핑 (소상공인 상가정보 CSV의 업종 분류를 확인한 뒤 적재 스펙에서 확정)
