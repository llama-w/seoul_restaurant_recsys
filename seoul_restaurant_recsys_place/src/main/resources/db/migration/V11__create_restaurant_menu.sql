-- 가게 메뉴 (spec/features/place-menus.md). data/menus 가 출처(source)별로 통째로 바꿔 넣는다
CREATE TABLE restaurant_menu (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    restaurant_id bigint NOT NULL REFERENCES restaurant (id),
    source varchar(30) NOT NULL,
    source_id varchar(100) NOT NULL,
    name varchar(200) NOT NULL,
    price int,
    position int NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (source, source_id)
);

-- 상세의 메뉴 순서와 추천의 메뉴 유무 확인
CREATE INDEX idx_restaurant_menu_restaurant ON restaurant_menu (restaurant_id, position);
