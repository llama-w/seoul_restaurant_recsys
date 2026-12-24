-- 탈퇴한 유저 (spec/features/auth-account-deletion.md). 늦게 온 리뷰 이벤트와 학습이 데이터를 되살리지 않게 한다.
-- Alembic 리비전(0003_create_deleted_user)과 통합 테스트 픽스처가 같은 파일을 읽는다.
-- 주의: 리비전이 드라이버로 직접 실행하므로 이 파일에 퍼센트 기호를 쓰지 않는다.

CREATE TABLE deleted_user (
    user_id bigint PRIMARY KEY,
    deleted_at timestamptz NOT NULL DEFAULT now()
);
