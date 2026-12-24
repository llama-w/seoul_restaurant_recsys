-- 탈퇴한 유저 (spec/features/auth-account-deletion.md). 남은 액세스 토큰으로 온 쓰기를 거절하는 데 쓴다
-- user_id 는 auth 소유라 FK 가 없고 다시 쓰이지 않는다
CREATE TABLE deleted_user (
    user_id bigint PRIMARY KEY,
    deleted_at timestamptz NOT NULL DEFAULT now()
);
