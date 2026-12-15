# 아키텍처 규약 (헥사고날)

모든 서비스(auth, place, recommend)는 헥사고날(Ports & Adapters)로 구성한다. 도메인 로직이 프레임워크, DB, 외부 서비스를 모르게 하는 것이 목적이다.

## 의존 방향
```
adapter(in) ──▶ application(port in → service) ──▶ domain
adapter(out) ──▶ implements port out ◀── application
```
- 의존은 항상 안쪽(domain)으로만 향한다. domain은 어떤 프레임워크도 import하지 않는다.
- application은 port(인터페이스)에만 의존한다. 구현체(JPA, Redis, HTTP)는 모른다.
- adapter끼리 직접 호출하지 않는다. 반드시 application을 거친다.

## 계층
| 계층 | 내용 | 예 (place) |
|---|---|---|
| `domain` | 엔티티, 값 객체, 도메인 규칙 | `Restaurant`, `BoundingBox` |
| `application/port/in` | 유스케이스 인터페이스 | `SearchRestaurantsUseCase` |
| `application/port/out` | 외부 의존 인터페이스 | `RestaurantQueryPort`, `RankingPort`, `EventPublishPort` |
| `application/service` | 유스케이스 구현, 트랜잭션 경계 | `SearchRestaurantsService` |
| `adapter/in` | REST 컨트롤러, 이벤트 소비자(Redis Streams) | `RestaurantController` |
| `adapter/out` | JPA/PostGIS, Redis, HTTP 클라이언트, 이벤트 발행(Redis Streams) | `RestaurantPersistenceAdapter`, `RecommendHttpAdapter` |

## 디렉터리
Kotlin (place), 기준 패키지 `com.example.seoul_restaurant_recsys_place`:
```
domain/
application/{port/in, port/out, service}/
adapter/{in/web, in/messaging, out/persistence, out/client, out/messaging}/
config/
```
`adapter/in/web`은 역할별로 나눈다 ([place-web-packages](../features/place-web-packages.md)):
```
controller/      # REST 컨트롤러만. DTO를 같은 파일에 두지 않는다
dto/request/     # 요청 DTO
dto/response/    # 응답 DTO
common/          # 공통 응답 형식, 예외 처리, 필터, 요청 파싱
```
- `adapter/out`의 DTO는 외부 API 요청·응답을 클래스로 받게 될 때 `adapter/out/client/dto`에 둔다. 빈 폴더는 만들지 않는다.

Python (auth, rc), `app/` 아래:
```
domain/
application/{port_in, port_out, service}/
adapter/{inbound/{web,messaging}, outbound/{persistence,cache,client}}/
core/            # 설정, 로깅, 예외 (프레임워크 공통)
main.py          # 조립(의존성 주입)만 담당
```
- Python은 `Protocol`로 port를 정의하고, FastAPI `Depends`로 조립한다.
- 기존 `app/routers/`는 `adapter/inbound/web/`으로 옮긴다.

## 규칙
- 웹 DTO, JPA 엔티티/ORM 모델은 adapter 전용. domain 모델과 서로 변환(매퍼)한다.
- 트랜잭션은 application service에서 시작한다. 컨트롤러와 domain에서는 열지 않는다.
  - 예외: place의 application 계층은 프레임워크를 모르는 순수 클래스라 `@Transactional`을 붙이지 않는다. 함께 원자적이어야 하는 쓰기는 port 메서드 하나로 묶고 adapter가 한 트랜잭션으로 처리한다 ([place-review-create](../features/place-review-create.md))
- 서비스 간 호출(place → recommend)과 이벤트 발행은 port out으로 추상화한다. 서킷 브레이커/타임아웃/폴백은 그 adapter 안에서 처리한다.
- 서비스가 작으므로 계층을 위한 빈 클래스는 만들지 않는다. 필요한 유스케이스가 생길 때 port를 추가한다.

## 테스트 (TDD)
| 대상 | 방법 |
|---|---|
| domain | 순수 단위 테스트 (프레임워크 없음). 가장 먼저 쓴다 |
| application service | port out을 fake/mock으로 대체한 단위 테스트 |
| adapter/in | 웹 슬라이스 테스트 (MockMvc, FastAPI TestClient) |
| adapter/out | 통합 테스트 (Testcontainers: PostGIS, Redis) |
| 서비스 간 계약 | `contracts/`의 스키마로 양쪽 검증 |

흐름: 유스케이스 테스트 작성 → 실패 확인 → domain/service 구현 → adapter 구현 → 통합 테스트.
