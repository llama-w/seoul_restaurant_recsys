-- 2자 검색어 인덱스 (spec/features/place-search-bigram.md).
-- trigram(V4)은 2자 검색어에서 인덱스를 못 써 344,254행을 전부 읽었다 (운영 "국밥" 0.8~1.4초).
-- 식 인덱스라 테이블은 다시 쓰지 않는다. 운영 빌드 약 2.5~4분 (로컬 44초 × CPU 3.3~5.4배).

-- 모든 2글자 조각. 가게 이름 가운데 포함("할매순대국밥")을 찾는다
CREATE FUNCTION bigrams(t text) RETURNS text[]
    LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
AS $$
SELECT ARRAY(SELECT substr(t, i, 2) FROM generate_series(1, char_length(t) - 1) AS i)
$$;

-- 공백으로 나눈 단어 중 2글자 이상인 것의 앞 2글자. 지역 묶음은 단어 앞부분만 비교한다
CREATE FUNCTION word_prefixes2(t text) RETURNS text[]
    LANGUAGE sql IMMUTABLE STRICT PARALLEL SAFE
AS $$
SELECT ARRAY(SELECT DISTINCT left(w, 2) FROM unnest(string_to_array(t, ' ')) AS w WHERE char_length(w) >= 2)
$$;

CREATE INDEX idx_restaurant_name_bigram ON restaurant USING gin (bigrams(name)) WHERE is_active;
CREATE INDEX idx_restaurant_jibun_prefix2 ON restaurant USING gin (word_prefixes2(jibun_address)) WHERE is_active;
CREATE INDEX idx_restaurant_road_prefix2 ON restaurant USING gin (word_prefixes2(road_address)) WHERE is_active;
