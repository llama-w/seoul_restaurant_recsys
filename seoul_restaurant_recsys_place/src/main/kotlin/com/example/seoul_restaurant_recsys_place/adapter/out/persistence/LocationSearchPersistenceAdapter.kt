package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.LocationSearchPort
import com.example.seoul_restaurant_recsys_place.domain.AddressGroup
import com.example.seoul_restaurant_recsys_place.domain.AreaGroup
import com.example.seoul_restaurant_recsys_place.domain.AreaKind
import com.example.seoul_restaurant_recsys_place.domain.MAX_ADDRESS_RESULTS
import com.example.seoul_restaurant_recsys_place.domain.MAX_AREA_RESULTS
import com.example.seoul_restaurant_recsys_place.domain.PlaceCluster
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository

/**
 * 이름·주소 검색. 모든 조건에 `LIKE '%검색어%'`를 두어 trigram GIN 인덱스(V4)로 후보를 줄인 뒤 세부 조건을 건다.
 * 주소 형식: 지번 `서울특별시 구 동 번지`, 도로명 `서울특별시 구 도로명 번호`.
 * 묶음·정렬의 문자열 비교는 `COLLATE "C"`: DB 기본 콜레이션(en_US.utf8) 정렬이 수만 행에서 수백 ms 걸린다.
 */
@Repository
class LocationSearchPersistenceAdapter(
    private val jdbc: JdbcClient,
) : LocationSearchPort {

    override fun findStationCluster(text: String): PlaceCluster =
        jdbc.sql(
            """
            SELECT count(*) AS cnt,
                   percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_Y(geom)) AS lat,
                   percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_X(geom)) AS lng
            FROM restaurant
            WHERE is_active AND name LIKE :contains ESCAPE '\'
            """.trimIndent()
        )
            .param("contains", contains(text))
            .query { rs, _ -> PlaceCluster(rs.getInt("cnt"), rs.getDouble("lat"), rs.getDouble("lng")) }
            .single()

    // 구 이름과 같으면 GU 1개를 먼저, 나머지는 가게 많은 순. 구 1개만 낼지는 도메인(areaResults)이 정한다
    override fun findAreaGroups(text: String): List<AreaGroup> =
        jdbc.sql(
            """
            WITH m AS (
                SELECT split_part(jibun_address, ' ', 2) AS gu,
                       split_part(jibun_address, ' ', 3) AS dong,
                       split_part(road_address, ' ', 3) AS road,
                       geom
                FROM restaurant
                WHERE is_active
                  AND (jibun_address LIKE :contains ESCAPE '\' OR road_address LIKE :contains ESCAPE '\')
            ), g AS (
                SELECT 'GU' AS kind, gu AS title, geom FROM m WHERE gu = :text
                UNION ALL
                SELECT 'DONG', gu || ' ' || dong, geom FROM m
                WHERE dong LIKE :prefix ESCAPE '\' OR (gu || ' ' || dong) LIKE :prefix ESCAPE '\'
                UNION ALL
                SELECT 'ROAD', gu || ' ' || road, geom FROM m
                WHERE road LIKE :prefix ESCAPE '\' OR (gu || ' ' || road) LIKE :prefix ESCAPE '\'
            )
            SELECT kind,
                   title COLLATE "C" AS title,
                   count(*) AS cnt,
                   percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_Y(geom)) AS lat,
                   percentile_cont(0.5) WITHIN GROUP (ORDER BY ST_X(geom)) AS lng
            FROM g
            GROUP BY kind, title COLLATE "C"
            ORDER BY (kind = 'GU') DESC, cnt DESC, title COLLATE "C"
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
            WHERE r.is_active AND r.name LIKE :contains ESCAPE '\'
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

/** LIKE 패턴에서 `%`, `_`, `\`를 글자 그대로 찾도록 `\`로 이스케이프한다 (`ESCAPE '\'`와 함께 쓴다). */
internal fun escapeLike(text: String): String =
    text.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
