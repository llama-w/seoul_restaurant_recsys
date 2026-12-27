package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import com.example.seoul_restaurant_recsys_place.domain.SpreadGrid
import com.example.seoul_restaurant_recsys_place.domain.SpreadSample
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository
import kotlin.math.cos

@Repository
class PlacePersistenceAdapter(
    private val jdbc: JdbcClient,
) : PlaceQueryPort {

    override fun categoryExists(code: String): Boolean =
        jdbc.sql("SELECT EXISTS (SELECT 1 FROM category WHERE code = :code)")
            .param("code", code)
            .query(Boolean::class.java)
            .single()

    // `&&`로 GiST 인덱스를 타는 bbox 후보 검색 후 인기순 정렬. 경계선 위의 점도 포함된다.
    // nearCenterFirst 면 동률을 가운데에서 가까운 순으로 (경도 차에 가운데 위도의 cos 를 곱한 거리의 제곱, 인덱스 없이 top-N 정렬)
    // spreadOverGrid 면 동률을 칸(SpreadGrid)마다 scatterKey 순으로 번호를 매겨 번호 순(같으면 칸 순)으로 고른다.
    // 이때 리뷰 수가 같으면 메뉴 있는 가게가 먼저다: 넓은 화면에서 후보 상한에 잘리지 않게 한다 (spec/features/place-menus.md)
    // 소분류 조건은 쉼표로 이은 문자열을 배열로 바꿔 쓴다 (코드에 쉼표가 없다. 빈 문자열은 빈 배열)
    override fun findActiveInBbox(
        bbox: BoundingBox,
        categoryCode: String?,
        limit: Int,
        excludedRawCategories: Set<String>,
        onlyRawCategories: Set<String>?,
        nearCenterFirst: Boolean,
        spreadOverGrid: Boolean,
    ): List<PlaceSummary> {
        val filter = mapOf(
            "minLng" to bbox.minLng,
            "minLat" to bbox.minLat,
            "maxLng" to bbox.maxLng,
            "maxLat" to bbox.maxLat,
            "category" to categoryCode,
            "excluded" to excludedRawCategories.joinToString(","),
            "only" to onlyRawCategories?.joinToString(","),
        )
        // 넓은 화면은 표본만 계산한다 (spec/features/place-recommend-sample.md)
        val sql = if (spreadOverGrid) SPREAD_SQL_BY_SAMPLE.getValue(SpreadSample.choose { countUpToCap(it, filter) }) else ORDERED_SQL
        return jdbc.sql(sql)
            .params(filter)
            .param("limit", limit)
            .param("nearCenter", nearCenterFirst)
            .param("centerLng", (bbox.minLng + bbox.maxLng) / 2)
            .param("centerLat", (bbox.minLat + bbox.maxLat) / 2)
            .param("lngScale", cos(Math.toRadians((bbox.minLat + bbox.maxLat) / 2)))
            .param("cellW", SpreadGrid.cellWidth(bbox))
            .param("cellH", SpreadGrid.cellHeight(bbox))
            .param("cols", SpreadGrid.COLS)
            .param("rows", SpreadGrid.ROWS)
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
                    rawCategory = rs.getString("raw_category"),
                    hasMenu = spreadOverGrid && rs.getBoolean("has_menu"),
                )
            }
            .list()
    }

    private fun countUpToCap(sample: SpreadSample, filter: Map<String, Any?>): Int =
        jdbc.sql(COUNT_SQL_BY_SAMPLE.getValue(sample)).params(filter).query(Int::class.java).single()

    internal companion object {
        private val COLUMNS = """
            r.id,
                   r.name,
                   r.category_code,
                   ST_Y(r.geom) AS lat,
                   ST_X(r.geom) AS lng,
                   COALESCE(s.review_count, 0) AS review_count,
                   s.rating_avg,
                   r.road_address,
                   r.raw_category
        """.trimIndent()

        /** 범위·업종·소분류 조건. `r.is_active` 는 부분 인덱스 조건과 맞춰 상수로 둔다 */
        private val FILTER = """
            r.is_active
              AND r.geom && ST_MakeEnvelope(:minLng, :minLat, :maxLng, :maxLat, 4326)
              AND (CAST(:category AS varchar) IS NULL OR r.category_code = :category)
              AND COALESCE(r.raw_category, '') <> ALL (string_to_array(CAST(:excluded AS text), ','))
              AND (CAST(:only AS text) IS NULL OR r.raw_category = ANY (string_to_array(CAST(:only AS text), ',')))
        """.trimIndent()

        val IN_BBOX = """
            SELECT $COLUMNS
            FROM restaurant r
            LEFT JOIN restaurant_stat s ON s.restaurant_id = r.id
            WHERE $FILTER
        """.trimIndent()

        /** 표본 단계의 bbox 후보. 리뷰가 있는 가게는 표본 밖이어도 넣는다. 단계 상한은 상수로 써야 부분 인덱스를 탄다 */
        private fun inBbox(sample: SpreadSample): String =
            if (sample == SpreadSample.ALL) {
                IN_BBOX
            } else {
                """
                $IN_BBOX AND r.sample_bucket < ${sample.maxBucket}
                UNION ALL
                SELECT $COLUMNS
                FROM restaurant_stat s
                JOIN restaurant r ON r.id = s.restaurant_id
                WHERE $FILTER AND s.review_count > 0 AND r.sample_bucket >= ${sample.maxBucket}
                """.trimIndent()
            }

        private fun countSql(sample: SpreadSample): String {
            val bucket = if (sample == SpreadSample.ALL) "" else " AND r.sample_bucket < ${sample.maxBucket}"
            return "SELECT count(*) FROM (SELECT 1 FROM restaurant r WHERE $FILTER$bucket LIMIT ${SpreadSample.CAP}) t"
        }

        val COUNT_SQL_BY_SAMPLE: Map<SpreadSample, String> = SpreadSample.entries.associateWith { countSql(it) }

        val ORDERED_SQL = """
            $IN_BBOX
            ORDER BY COALESCE(s.review_count, 0) DESC,
                     CASE WHEN :nearCenter
                          THEN power((ST_X(r.geom) - :centerLng) * :lngScale, 2) + power(ST_Y(r.geom) - :centerLat, 2)
                     END ASC,
                     r.id ASC
            LIMIT :limit
        """.trimIndent()

        /** 칸 안 순서 [SpreadGrid.scatterKey] 의 SQL 판 (컬럼 id 를 쓴다) */
        const val SCATTER_KEY_SQL = "((id::bigint % 4294967296) * 1597334677) % 4294967296"

        private fun spreadSql(sample: SpreadSample) = """
            WITH c AS (
                SELECT b.*,
                       EXISTS (SELECT 1 FROM restaurant_menu m WHERE m.restaurant_id = b.id) AS has_menu,
                       LEAST(GREATEST(floor((b.lng - :minLng) / :cellW)::int, 0), :cols - 1) AS col,
                       LEAST(GREATEST(floor((b.lat - :minLat) / :cellH)::int, 0), :rows - 1) AS row
                FROM (${inBbox(sample)}) b
            ), ranked AS (
                SELECT c.*,
                       row_number() OVER (
                           PARTITION BY review_count, has_menu, row, col
                           ORDER BY $SCATTER_KEY_SQL, id
                       ) AS n
                FROM c
            )
            SELECT id, name, category_code, lat, lng, review_count, rating_avg, road_address, raw_category, has_menu
            FROM ranked
            ORDER BY review_count DESC, has_menu DESC, n, row, col
            LIMIT :limit
        """.trimIndent()

        val SPREAD_SQL_BY_SAMPLE: Map<SpreadSample, String> = SpreadSample.entries.associateWith { spreadSql(it) }
    }
}
