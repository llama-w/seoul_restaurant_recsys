-- rc 소유 테이블. 여러 번 실행해도 안전하다 (IF NOT EXISTS).
-- 4일차에 rc Alembic 도입 시 이관한다 (spec/features/recommend-als-training.md).
-- interaction DDL 은 data/sim_users/schema.sql 이 임시로 갖고 있다.

CREATE TABLE IF NOT EXISTS model_run (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    trained_at timestamptz NOT NULL,
    params jsonb NOT NULL,
    metrics jsonb
);
