CREATE EXTENSION IF NOT EXISTS postgis;

CREATE TABLE category (
    code varchar(30) PRIMARY KEY,
    name varchar(50) NOT NULL
);

INSERT INTO category (code, name) VALUES
    ('KOREAN', '한식'),
    ('CHINESE', '중식'),
    ('JAPANESE', '일식'),
    ('WESTERN', '양식'),
    ('SNACK', '분식'),
    ('CHICKEN', '치킨'),
    ('FASTFOOD', '패스트푸드'),
    ('CAFE', '카페/디저트'),
    ('PUB', '주점'),
    ('ETC', '기타');

CREATE TABLE restaurant (
    id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    source varchar(30) NOT NULL,
    source_id varchar(100) NOT NULL,
    name varchar(200) NOT NULL,
    category_code varchar(30) NOT NULL REFERENCES category (code),
    raw_category varchar(100),
    road_address varchar(300),
    jibun_address varchar(300),
    geom geometry(Point, 4326) NOT NULL,
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_restaurant_source UNIQUE (source, source_id)
);

CREATE INDEX idx_restaurant_geom ON restaurant USING gist (geom);
CREATE INDEX idx_restaurant_category ON restaurant (category_code);

CREATE TABLE restaurant_stat (
    restaurant_id bigint PRIMARY KEY REFERENCES restaurant (id),
    review_count int NOT NULL DEFAULT 0,
    rating_avg numeric(3, 2),
    updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX idx_restaurant_stat_review_count ON restaurant_stat (review_count DESC);
