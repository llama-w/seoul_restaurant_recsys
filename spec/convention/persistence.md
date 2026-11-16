# 영속성 규약 (ORM과 SQL)

## 원칙
**기본은 ORM, 쿼리 자체가 핵심인 곳은 SQL을 직접 쓴다. 어느 쪽이든 선택은 port 뒤(adapter 안)에 숨긴다.**

| 상황 | 선택 |
|---|---|
| 생성/수정/삭제, 단순 조회, 연관관계와 트랜잭션이 얽힌 변경 | **ORM** (Kotlin: Spring Data JPA, Python: SQLAlchemy ORM) |
| PostGIS 공간 쿼리, 여러 테이블 조인과 집계/정렬, 대량 upsert/`COPY`, 인덱스 사용을 `EXPLAIN`으로 통제해야 하는 읽기 | **SQL 직접** (Kotlin: `JdbcClient`, Python: SQLAlchemy `text`/Core 또는 `psycopg`) |
| 동적 조건이 많은 조회 (Kotlin) | JPA + QueryDSL 또는 Kotlin JDSL을 검토. 실제로 필요해질 때 도입한다 (QueryDSL은 코드 생성 설정이 필요하므로 미리 넣지 않는다) |

## 현황
| 서비스 | 쿼리 | 방식 | 이유 |
|---|---|---|---|
| place | bbox 음식점 조회 | SQL (`JdbcClient`) | `&&`(GiST), `ST_MakeEnvelope`, 조인과 정렬을 그대로 통제하고 `hibernate-spatial` 의존성을 피함 |
| place | 리뷰 등록 | JPA | 상태가 바뀌는 변경과 트랜잭션 |
| place | `restaurant_stat` 갱신 | SQL upsert (리뷰 재집계) | 동시 리뷰에서도 원자적이고, 언제 실행해도 같은 파생값 ([place-review-create](../features/place-review-create.md)) |
| auth | `users`, `refresh_token` | SQLAlchemy ORM | 단순 CRUD. 행 잠금은 `with_for_update()`, 동시 가입은 `ON CONFLICT DO NOTHING` |
| data | 음식점 대량 적재 | SQL (`psycopg`) | 14만 건 upsert, 스키마는 place의 Flyway가 소유 |
| rc | (미정) | 집계/대량 읽기는 SQL, 나머지는 ORM | 구현 시점에 결정 |

## 규칙
- 선택은 adapter 안에 둔다. application과 domain은 ORM 엔티티나 SQL을 모른다. 엔티티와 도메인 모델은 서로 변환(매핑)한다
- **스키마의 진실은 마이그레이션**(Flyway, Alembic)이다. ORM이 스키마를 만들거나 바꾸게 하지 않는다 (`ddl-auto`는 `none` 또는 `validate`)
- SQL을 직접 쓸 때는 이유를 코드 주석 한 줄로 남기고, 인덱스를 타야 하는 쿼리는 `EXPLAIN` 결과로 확인한다
- 새 쿼리를 추가할 때 위 표의 기준으로 방식을 고르고, 애매하면 스펙의 "결정 사항"에 근거를 적는다
- JPA 엔티티가 처음 생기는 시점(리뷰 기능)에 `spring.jpa.hibernate.ddl-auto=validate`를 설정한다. 그때까지 JPA 의존성과 `allOpen` 설정은 유지한다
