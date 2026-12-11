-- 온보딩·내 정보의 음식 취향 (spec/features/user-onboarding.md). 음식 코드는 앱용 코드(예: SUSHI)
-- user_id 는 auth 소유라 FK 가 없다 (review 와 같음). 행이 있으면 온보딩을 마친 것이다
CREATE TABLE user_food_preference (
    user_id bigint PRIMARY KEY,
    likes text[] NOT NULL DEFAULT '{}',
    dislikes text[] NOT NULL DEFAULT '{}',
    updated_at timestamptz NOT NULL DEFAULT now()
);
