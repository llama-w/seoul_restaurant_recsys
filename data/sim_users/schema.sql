-- 합성 유저 적재용 스키마. 여러 번 실행해도 안전하다 (IF NOT EXISTS).
-- sim.persona의 정본은 이 파일이다.
-- public.interaction은 원래 rc 서비스 마이그레이션이 정본이다. rc에 첫 마이그레이션이 생기면
-- 이 파일에서 interaction 부분을 지운다 (spec/features/data-sim-load.md).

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

CREATE TABLE IF NOT EXISTS public.interaction (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id bigint NOT NULL,
    restaurant_id bigint NOT NULL,
    event_type varchar(20) NOT NULL,
    rating smallint,
    occurred_at timestamptz NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_interaction_user_occurred ON public.interaction (user_id, occurred_at);
CREATE INDEX IF NOT EXISTS idx_interaction_occurred ON public.interaction (occurred_at);
