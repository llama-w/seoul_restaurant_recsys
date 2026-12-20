-- 즐겨찾기 폴더 (spec/features/place-bookmark-folders.md). user_id 는 auth 소유라 FK 가 없다 (bookmark 와 같음)
-- 사람당 50개, 폴더당 500곳 상한은 저장할 때 유저별 advisory lock 으로 지킨다
CREATE TABLE bookmark_folder (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id bigint NOT NULL,
    name varchar(20) NOT NULL,
    emoji varchar(16) NOT NULL DEFAULT '📁',
    visibility varchar(10) NOT NULL DEFAULT 'PRIVATE' CHECK (visibility IN ('PRIVATE', 'PUBLIC')),
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_bookmark_folder_user_name UNIQUE (user_id, name)
);

CREATE TABLE bookmark_folder_item (
    folder_id bigint NOT NULL REFERENCES bookmark_folder (id) ON DELETE CASCADE,
    restaurant_id bigint NOT NULL REFERENCES restaurant (id),
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (folder_id, restaurant_id)
);
