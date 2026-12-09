-- rc 첫 리비전 DDL. 모두 IF NOT EXISTS 라 3일차 schema.sql 로 이미 만든 개발 DB에서도 그대로 통과한다.
-- Alembic 리비전(0001_create_rc_tables)과 data 통합 테스트가 같은 파일을 읽는다.
-- 주의: 리비전이 드라이버로 직접 실행하므로 이 파일에 퍼센트 기호를 쓰지 않는다.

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

CREATE TABLE IF NOT EXISTS model_run (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    trained_at timestamptz NOT NULL,
    params jsonb NOT NULL,
    metrics jsonb
);
