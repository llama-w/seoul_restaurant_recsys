-- 합성 유저 적재용 스키마. 여러 번 실행해도 안전하다 (IF NOT EXISTS).
-- sim.persona의 정본은 이 파일이다.
-- public.interaction은 rc 서비스의 Alembic 리비전이 정본이다 (alembic upgrade head 먼저).
-- 이 파일은 sim.* 만 만든다.

CREATE SCHEMA IF NOT EXISTS sim;

CREATE TABLE IF NOT EXISTS sim.persona (
    user_id bigint PRIMARY KEY,
    category_pref jsonb NOT NULL,
    price_tier smallint NOT NULL,
    home_lng double precision NOT NULL,
    home_lat double precision NOT NULL,
    work_lng double precision NOT NULL,
    work_lat double precision NOT NULL,
    distance_sensitivity double precision NOT NULL
);

-- 이벤트 생성에 쓴 음식점 스냅샷. recommend 오프라인 평가가 place 를 읽지 않고 쓴다.
-- 정본은 이 파일이다 (spec/features/recommend-offline-evaluation.md).
CREATE TABLE IF NOT EXISTS sim.restaurant_ref (
    restaurant_id bigint PRIMARY KEY,
    category_code varchar NOT NULL,
    lng double precision NOT NULL,
    lat double precision NOT NULL
);
