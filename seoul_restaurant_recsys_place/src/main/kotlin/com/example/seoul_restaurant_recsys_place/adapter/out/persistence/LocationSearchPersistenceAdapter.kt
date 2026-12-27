package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.LocationSearchPort
import com.example.seoul_restaurant_recsys_place.domain.AddressGroup
import com.example.seoul_restaurant_recsys_place.domain.AreaGroup
import com.example.seoul_restaurant_recsys_place.domain.AreaKind
import com.example.seoul_restaurant_recsys_place.domain.MAX_ADDRESS_RESULTS
import com.example.seoul_restaurant_recsys_place.domain.MAX_AREA_RESULTS
import com.example.seoul_restaurant_recsys_place.domain.PlaceCluster
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.STATION_RADIUS_METERS
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository

/**
 * 이름·주소 검색. 모든 조건에 `LIKE '%검색어%'`를 두어 trigram GIN 인덱스(V4)로 후보를 줄인 뒤 세부 조건을 건다.
 * 2글자 검색어는 trigram 을 못 써서 2글자 조각·단어 앞부분 인덱스(V15)로 줄인다 ([nameFilter], [areaFilter]).
 * 주소 형식: 지번 `시·도 [시·군] [구] 동·가·읍·면 [리] 번지`, 도로명 `시·도 [시·군] [구] [읍·면] 도로명 번호`.
 * 묶음·정렬의 문자열 비교는 `COLLATE "C"`: DB 기본 콜레이션(en_US.utf8) 정렬이 수만 행에서 수백 ms 걸린다.
 */
@Repository
class LocationSearchPersistenceAdapter(
    private val jdbc: JdbcClient,
) : LocationSearchPort {

    override fun findStationCluster(text: String): PlaceCluster =
        jdbc.sql(
            """
            WITH c AS (
                SELECT geom FROM restaurant
                WHERE is_active AND ${nameFilter("name", text)}
            ), med AS (
                SELECT count(*) AS cnt,
                       percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_Y(geom)) AS lat,
                       percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_X(geom)) AS lng
                FROM c
            )
            SELECT med.cnt, med.lat, med.lng,
                   (SELECT count(*) FROM c
                    WHERE ST_DWithin(c.geom::geography, ST_SetSRID(ST_MakePoint(med.lng, med.lat), 4326)::geography, :radius)
                   ) AS nearby
            FROM med
            """.trimIndent()
        )
            .param("text", text)
            .param("contains", contains(text))
            .param("radius", STATION_RADIUS_METERS)
            .query { rs, _ ->
                PlaceCluster(rs.getInt("cnt"), rs.getDouble("lat"), rs.getDouble("lng"), rs.getInt("nearby"))
            }
            .single()

    // 시·군·구 이름과 같은 묶음(SI, GU)을 먼저, 나머지는 가게 많은 순. 무엇을 낼지는 도메인(areaResults)이 정한다.
    // 지번 주소에서 시·도, 시·군, 구, 동·가·읍·면을, 도로명 주소에서 (읍·면을 건너뛴) 도로명을 뽑는다.
    // 정규식(regexp_match)은 열마다 다시 계산돼 수 배 느려서 공백으로 나눈 배열과 끝 글자로 판단한다 (m은 한 번만 계산)
    // 제목 앞머리: 서울은 없음(`강남구 역삼동`), 광역시는 `인천 `, 도는 시·군이 맨 앞(`성남시 분당구 정자동`)
    override fun findAreaGroups(text: String): List<AreaGroup> =
        jdbc.sql(
            """
            WITH m AS MATERIALIZED (
                SELECT string_to_array(jibun_address, ' ') AS j, string_to_array(road_address, ' ') AS r, geom
                FROM restaurant
                WHERE is_active
                  AND ${areaFilter(text)}
            ), a AS (
                SELECT j, r, geom,
                       CASE WHEN right(j[2], 1) IN ('시', '군') THEN j[2] END AS si,
                       CASE WHEN right(j[2], 1) = '구' THEN j[2]
                            WHEN right(j[2], 1) IN ('시', '군') AND right(j[3], 1) = '구' THEN j[3] END AS gu
                FROM m
            ), b AS (
                SELECT j, r, geom, si, gu, 2 + (si IS NOT NULL)::int + (gu IS NOT NULL)::int AS k FROM a
            ), p AS (
                SELECT CASE WHEN j[1] LIKE '%광역시' THEN left(j[1], -3) || ' ' ELSE '' END AS area,
                       si, gu,
                       j[3 + (si IS NOT NULL AND gu IS NOT NULL)::int] AS dong,
                       CASE WHEN right(r[k], 1) IN ('읍', '면') THEN r[k + 1] ELSE r[k] END AS road,
                       geom
                FROM b
            ), g AS (
                SELECT 'SI' AS kind, area || si AS title, geom FROM p
                WHERE si = :text OR left(si, -1) = :text
                UNION ALL
                SELECT 'GU', area || concat_ws(' ', si, gu), geom FROM p
                WHERE gu = :text OR (gu IS NOT NULL AND concat_ws(' ', si, gu) = :text)
                UNION ALL
                SELECT 'DONG', area || concat_ws(' ', si, gu, dong), geom FROM p
                WHERE dong LIKE :prefix ESCAPE '\'
                   OR concat_ws(' ', gu, dong) LIKE :prefix ESCAPE '\'
                   OR concat_ws(' ', si, dong) LIKE :prefix ESCAPE '\'
                   OR concat_ws(' ', si, gu, dong) LIKE :prefix ESCAPE '\'
                UNION ALL
                SELECT 'ROAD', area || concat_ws(' ', si, gu, road), geom FROM p
                WHERE road LIKE :prefix ESCAPE '\'
                   OR concat_ws(' ', gu, road) LIKE :prefix ESCAPE '\'
                   OR concat_ws(' ', si, road) LIKE :prefix ESCAPE '\'
                   OR concat_ws(' ', si, gu, road) LIKE :prefix ESCAPE '\'
            )
            SELECT kind,
                   title COLLATE "C" AS title,
                   count(*) AS cnt,
                   percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_Y(geom)) AS lat,
                   percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_X(geom)) AS lng
            FROM g
            GROUP BY kind, title COLLATE "C"
            ORDER BY (kind IN ('SI', 'GU')) DESC, cnt DESC, title COLLATE "C"
            LIMIT :limit
            """.trimIndent()
        )
            .param("text", text)
            .param("contains", contains(text))
            .param("prefix", escapeLike(text) + "%")
            .param("limit", MAX_AREA_RESULTS + 1)
            .query { rs, _ ->
                AreaGroup(
                    kind = AreaKind.valueOf(rs.getString("kind")),
                    title = rs.getString("title"),
                    count = rs.getInt("cnt"),
                    lat = rs.getDouble("lat"),
                    lng = rs.getDouble("lng"),
                )
            }
            .list()

    // strpos 는 글자 그대로 찾으므로 검색어를 이스케이프하지 않는다. 번지 끝 확인은 첫 위치 기준
    override fun findAddressGroups(text: String): List<AddressGroup> =
        jdbc.sql(
            """
            WITH a AS (
                SELECT road_address AS address, geom FROM restaurant
                WHERE is_active AND road_address LIKE :contains ESCAPE '\'
                UNION ALL
                SELECT jibun_address, geom FROM restaurant
                WHERE is_active AND jibun_address LIKE :contains ESCAPE '\'
            )
            SELECT address COLLATE "C" AS address,
                   count(*) AS cnt,
                   percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_Y(geom)) AS lat,
                   percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_X(geom)) AS lng
            FROM a
            WHERE substr(address, strpos(address, :text) + char_length(:text), 1) NOT BETWEEN '0' AND '9'
            GROUP BY address COLLATE "C"
            ORDER BY cnt DESC, address COLLATE "C"
            LIMIT :limit
            """.trimIndent()
        )
            .param("text", text)
            .param("contains", contains(text))
            .param("limit", MAX_ADDRESS_RESULTS)
            .query { rs, _ ->
                AddressGroup(rs.getString("address"), rs.getInt("cnt"), rs.getDouble("lat"), rs.getDouble("lng"))
            }
            .list()

    override fun findPlacesByName(text: String, limit: Int): List<PlaceSummary> =
        jdbc.sql(
            """
            SELECT r.id,
                   r.name,
                   r.category_code,
                   ST_Y(r.geom) AS lat,
                   ST_X(r.geom) AS lng,
                   COALESCE(s.review_count, 0) AS review_count,
                   s.rating_avg,
                   r.road_address
            FROM restaurant r
            LEFT JOIN restaurant_stat s ON s.restaurant_id = r.id
            WHERE r.is_active AND ${nameFilter("r.name", text)}
            ORDER BY CASE WHEN r.name = :text THEN 0 WHEN r.name LIKE :prefix ESCAPE '\' THEN 1 ELSE 2 END,
                     COALESCE(s.review_count, 0) DESC,
                     r.id
            LIMIT :limit
            """.trimIndent()
        )
            .param("text", text)
            .param("contains", contains(text))
            .param("prefix", escapeLike(text) + "%")
            .param("limit", limit)
            .query { rs, _ ->
                PlaceSummary(
                    id = rs.getLong("id"),
                    name = rs.getString("name"),
                    category = rs.getString("category_code"),
                    lat = rs.getDouble("lat"),
                    lng = rs.getDouble("lng"),
                    reviewCount = rs.getInt("review_count"),
                    ratingAvg = rs.getBigDecimal("rating_avg")?.toDouble(),
                    roadAddress = rs.getString("road_address"),
                )
            }
            .list()

    private fun contains(text: String) = "%" + escapeLike(text) + "%"
}

/** 검색어가 정확히 2글자(코드 포인트)면 trigram 이 못 쓰여 2글자 조각·단어 앞부분 인덱스(V15)를 쓴다. */
private fun isTwoChars(text: String) = text.codePointCount(0, text.length) == 2

/**
 * 가게 이름 조건. 2글자면 `bigrams(이름) @> ARRAY[검색어]`를 더한다 (2글자에서는 LIKE '%검색어%'와 같은 행).
 * 쿼리에 `:text`, `:contains` 파라미터가 있어야 한다.
 */
internal fun nameFilter(column: String, text: String): String {
    val like = "$column LIKE :contains ESCAPE '\\'"
    return if (isTwoChars(text)) "bigrams($column) @> ARRAY[CAST(:text AS text)] AND $like" else like
}

/**
 * 지역 묶음 후보 조건. 2글자면 주소 단어 앞 2글자로 고른다. 뒤의 SI·GU·DONG·ROAD 조건은 모두 단어 앞부분과
 * 비교하므로 결과 묶음은 LIKE '%검색어%' 후보와 같다 (spec/features/place-search-bigram.md).
 */
internal fun areaFilter(text: String): String =
    if (isTwoChars(text)) {
        "(word_prefixes2(jibun_address) @> ARRAY[CAST(:text AS text)] OR word_prefixes2(road_address) @> ARRAY[CAST(:text AS text)])"
    } else {
        "(jibun_address LIKE :contains ESCAPE '\\' OR road_address LIKE :contains ESCAPE '\\')"
    }

/** LIKE 패턴에서 `%`, `_`, `\`를 글자 그대로 찾도록 `\`로 이스케이프한다 (`ESCAPE '\'`와 함께 쓴다). */
internal fun escapeLike(text: String): String =
    text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
