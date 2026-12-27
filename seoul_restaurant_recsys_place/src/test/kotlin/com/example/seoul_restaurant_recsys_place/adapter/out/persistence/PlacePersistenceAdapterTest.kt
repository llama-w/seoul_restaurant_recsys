package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.domain.SpreadGrid
import com.example.seoul_restaurant_recsys_place.domain.SpreadSample
import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.domain.BoundingBox
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.annotation.Import
import org.springframework.jdbc.core.simple.JdbcClient
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

@SpringBootTest
@Import(TestcontainersConfig::class)
class PlacePersistenceAdapterTest {

    @Autowired
    lateinit var adapter: PlacePersistenceAdapter

    @Autowired
    lateinit var jdbc: JdbcClient

    // 서울 시청 부근을 포함하는 화면
    private val bbox = BoundingBox(126.9, 37.5, 127.1, 37.6)

    @BeforeEach
    fun cleanUp() {
        jdbc.sql("TRUNCATE restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
    }

    private fun insertRestaurant(
        name: String,
        lng: Double,
        lat: Double,
        category: String = "KOREAN",
        active: Boolean = true,
        reviewCount: Int? = null,
        ratingAvg: Double? = null,
        roadAddress: String? = null,
    ): Long {
        val id = jdbc.sql(
            """
            INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active, road_address, jibun_address)
            VALUES ('test', :sourceId, :name, :category, ST_SetSRID(ST_MakePoint(:lng, :lat), 4326), :active,
                    :roadAddress, '지번 주소')
            RETURNING id
            """.trimIndent()
        )
            .param("sourceId", name)
            .param("name", name)
            .param("category", category)
            .param("lng", lng)
            .param("lat", lat)
            .param("active", active)
            .param("roadAddress", roadAddress)
            .query(Long::class.java)
            .single()
        if (reviewCount != null) {
            jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count, rating_avg) VALUES (:id, :count, :avg)")
                .param("id", id)
                .param("count", reviewCount)
                .param("avg", ratingAvg)
                .update()
        }
        return id
    }

    @Test
    fun `bbox 안의 음식점만 반환하고 경계선 위도 포함한다`() {
        insertRestaurant("안", 127.0, 37.55)
        insertRestaurant("경계", 126.9, 37.5)
        insertRestaurant("밖", 128.0, 35.0)

        val names = adapter.findActiveInBbox(bbox, null, 50).map { it.name }

        assertEquals(setOf("안", "경계"), names.toSet())
    }

    @Test
    fun `폐업한 음식점은 반환하지 않는다`() {
        insertRestaurant("영업", 127.0, 37.55)
        insertRestaurant("폐업", 127.0, 37.56, active = false)

        assertEquals(listOf("영업"), adapter.findActiveInBbox(bbox, null, 50).map { it.name })
    }

    @Test
    fun `reviewCount 내림차순 동률이면 id 오름차순으로 정렬한다`() {
        insertRestaurant("적음", 127.0, 37.51, reviewCount = 1)
        insertRestaurant("많음", 127.0, 37.52, reviewCount = 9)
        insertRestaurant("동률A", 127.0, 37.53, reviewCount = 5)
        insertRestaurant("동률B", 127.0, 37.54, reviewCount = 5)

        val names = adapter.findActiveInBbox(bbox, null, 50).map { it.name }

        assertEquals(listOf("많음", "동률A", "동률B", "적음"), names)
    }

    @Test
    fun `category로 필터링한다`() {
        insertRestaurant("한식당", 127.0, 37.51, category = "KOREAN")
        insertRestaurant("카페", 127.0, 37.52, category = "CAFE")

        val result = adapter.findActiveInBbox(bbox, "CAFE", 50)

        assertEquals(listOf("카페"), result.map { it.name })
        assertEquals("CAFE", result.single().category)
    }

    @Test
    fun `limit만큼만 반환한다`() {
        repeat(5) { insertRestaurant("식당$it", 127.0, 37.5 + it * 0.01, reviewCount = it) }

        assertEquals(3, adapter.findActiveInBbox(bbox, null, 3).size)
    }

    @Test
    fun `통계가 없는 음식점은 reviewCount 0 ratingAvg null로 반환한다`() {
        insertRestaurant("통계없음", 127.0, 37.55)

        val place = adapter.findActiveInBbox(bbox, null, 50).single()

        assertEquals(0, place.reviewCount)
        assertNull(place.ratingAvg)
    }

    @Test
    fun `좌표와 통계를 매핑한다`() {
        val id = insertRestaurant("매핑", 127.01, 37.55, reviewCount = 12, ratingAvg = 4.35)

        val place = adapter.findActiveInBbox(bbox, null, 50).single()

        assertEquals(id, place.id)
        assertEquals(127.01, place.lng, 1e-9)
        assertEquals(37.55, place.lat, 1e-9)
        assertEquals(12, place.reviewCount)
        assertEquals(4.35, place.ratingAvg!!, 1e-9)
    }

    @Test
    fun `도로명 주소를 매핑하고 없으면 지번 주소로 대신하지 않고 null`() {
        insertRestaurant("주소있음", 127.0, 37.51, reviewCount = 2, roadAddress = "서울특별시 중구 세종대로 110")
        insertRestaurant("주소없음", 127.0, 37.52, reviewCount = 1)

        val byName = adapter.findActiveInBbox(bbox, null, 50).associateBy { it.name }

        assertEquals("서울특별시 중구 세종대로 110", byName.getValue("주소있음").roadAddress)
        assertNull(byName.getValue("주소없음").roadAddress)
    }

    @Test
    fun `bbox 안에 음식점이 없으면 빈 목록을 반환한다`() {
        assertTrue(adapter.findActiveInBbox(bbox, null, 50).isEmpty())
    }

    @Test
    fun `category 존재 여부를 확인한다`() {
        assertTrue(adapter.categoryExists("KOREAN"))
        assertFalse(adapter.categoryExists("NOPE"))
    }

    @Test
    fun `ASIAN 카테고리가 존재한다`() {
        assertTrue(adapter.categoryExists("ASIAN"))
    }

    // ---- 소분류 조건 (spec/features/user-onboarding.md)

    private fun setRaw(id: Long, raw: String?) {
        jdbc.sql("UPDATE restaurant SET raw_category = :raw WHERE id = :id").param("raw", raw).param("id", id).update()
    }

    @Test
    fun `싫은 소분류는 빼고 소분류가 없는 음식점은 남기며 rawCategory를 매핑한다`() {
        setRaw(insertRestaurant("카페", 127.0, 37.51, reviewCount = 3), "I21201")
        setRaw(insertRestaurant("빵집", 127.0, 37.52, reviewCount = 2), "I21001")
        insertRestaurant("소분류없음", 127.0, 37.53, reviewCount = 1)

        val result = adapter.findActiveInBbox(bbox, null, 50, excludedRawCategories = setOf("I21201", "I20101"))

        assertEquals(listOf("빵집", "소분류없음"), result.map { it.name })
        assertEquals(listOf("I21001", null), result.map { it.rawCategory })
    }

    @Test
    fun `onlyRawCategories가 있으면 그 소분류만, 빈 집합이면 하나도 없다`() {
        setRaw(insertRestaurant("초밥", 127.0, 37.51), "I20301")
        setRaw(insertRestaurant("해산물", 127.0, 37.52), "I20113")
        insertRestaurant("소분류없음", 127.0, 37.53)

        val names = adapter.findActiveInBbox(bbox, null, 50, onlyRawCategories = setOf("I20301", "I20113")).map { it.name }

        assertEquals(setOf("초밥", "해산물"), names.toSet())
        assertEquals(emptyList(), adapter.findActiveInBbox(bbox, null, 50, onlyRawCategories = emptySet()))
    }

    @Test
    fun `nearCenterFirst면 리뷰 수가 같을 때 가운데(127_0, 37_55)에서 가까운 순, 아니면 id 순`() {
        // 가운데에서 경도 0.02 동쪽(약 1.6km)이 위도 0.019 북쪽(약 2.1km)보다 가깝다: 경도 1도가 더 짧다
        insertRestaurant("먼북쪽", 127.0, 37.569, reviewCount = 0)
        insertRestaurant("동쪽", 127.02, 37.55, reviewCount = 0)
        insertRestaurant("가운데", 127.0, 37.55)
        insertRestaurant("인기", 127.09, 37.59, reviewCount = 5)

        val near = adapter.findActiveInBbox(bbox, null, 50, nearCenterFirst = true).map { it.name }
        val byId = adapter.findActiveInBbox(bbox, null, 50).map { it.name }

        assertEquals(listOf("인기", "가운데", "동쪽", "먼북쪽"), near)
        assertEquals(listOf("인기", "먼북쪽", "동쪽", "가운데"), byId)
    }

    @Test
    fun `spreadOverGrid면 리뷰 있는 가게를 먼저, 나머지는 4x5 칸을 돌아가며 칸 안은 scatterKey 순으로 고른다`() {
        // bbox 가로 0.2 / 4 = 0.05, 세로 0.1 / 5 = 0.02. 서남쪽 칸(0,0)에 세 곳, 동북쪽 칸에 한 곳
        insertRestaurant("서남-가운데", 126.925, 37.51)
        insertRestaurant("서남-가장자리", 126.901, 37.501)
        insertRestaurant("서남-옆", 126.93, 37.51)
        insertRestaurant("동북", 127.09, 37.59)
        insertRestaurant("인기", 127.0, 37.55, reviewCount = 3, ratingAvg = 1.0)

        val spread = adapter.findActiveInBbox(bbox, null, 50, nearCenterFirst = true, spreadOverGrid = true)
        val southWest = spread.filter { it.name.startsWith("서남") }.sortedBy { SpreadGrid.scatterKey(it.id) }.map { it.name }
        val firstThree = adapter.findActiveInBbox(bbox, null, 3, spreadOverGrid = true).map { it.name }

        assertEquals(listOf("인기", southWest[0], "동북", southWest[1], southWest[2]), spread.map { it.name })
        assertEquals(listOf("인기", southWest[0], "동북"), firstThree)
    }

    /** QA 1회차 Important: id 가 커도 SQL 이 넘치지 않고 Kotlin 과 같은 값을 낸다 */
    @Test
    fun `SQL scatterKey는 큰 id에서도 넘치지 않고 Kotlin scatterKey와 같다`() {
        val ids = listOf(1L, 627_342L, 3_474_701_544L, 4_294_967_296L + 7, Long.MAX_VALUE)

        val fromSql = ids.map { id ->
            jdbc.sql("SELECT ${PlacePersistenceAdapter.SCATTER_KEY_SQL} FROM (SELECT :id::bigint AS id) t").param("id", id).query(Long::class.java).single()
        }

        assertEquals(ids.map { SpreadGrid.scatterKey(it) }, fromSql)
    }

    @Test
    fun `spreadOverGrid는 bbox 경계 위의 가게도 가장 가까운 칸에 넣는다`() {
        insertRestaurant("동북-모서리", 127.1, 37.6)
        insertRestaurant("서남-모서리", 126.9, 37.5)

        assertEquals(setOf("동북-모서리", "서남-모서리"), adapter.findActiveInBbox(bbox, null, 50, spreadOverGrid = true).map { it.name }.toSet())
    }

    // --- spec/features/place-recommend-sample.md 인수 조건 7~11 ---

    /** 시청 부근 0.2 x 0.1 범위에 count 곳을 격자로 넣는다 (SQL 한 번) */
    private fun insertMany(count: Int) {
        jdbc.sql(
            """
            INSERT INTO restaurant (source, source_id, name, category_code, geom)
            SELECT 'bulk', 'b' || g, '가게 ' || g, 'KOREAN',
                   ST_SetSRID(ST_MakePoint(126.9001 + (g % 200) * 0.000999, 37.5001 + (g / 200) * (0.0998 / ceil(:count / 200.0))), 4326)
            FROM generate_series(1, :count) g
            """.trimIndent()
        ).param("count", count).update()
    }

    private fun bucketOf(id: Long): Int =
        jdbc.sql("SELECT sample_bucket FROM restaurant WHERE id = :id").param("id", id).query(Int::class.java).single()

    @Test
    fun `sample_bucket 컬럼은 Kotlin sampleBucket 과 같다`() {
        val ids = (1..300).map { insertRestaurant("가게$it", 127.0, 37.55) }

        assertEquals(ids.map { SpreadGrid.sampleBucket(it) }, ids.map { bucketOf(it) })
    }

    @Test
    fun `범위 안 가게가 상한보다 적으면 표본 없이 전부에서 고른다`() {
        insertMany(2_000)

        val spread = adapter.findActiveInBbox(bbox, null, 2_000, spreadOverGrid = true)

        assertEquals(2_000, spread.size)
        assertTrue(spread.any { SpreadGrid.sampleBucket(it.id) >= 4 })
    }

    @Test
    fun `범위 안 가게가 상한 이상이면 리뷰 없는 후보는 sample_bucket 4 미만에서만 나온다`() {
        insertMany(SpreadSample.CAP + 4_000)

        // limit 을 표본(약 1/16 = 1,250곳)보다 크게 줘야 표본만 계산했는지 드러난다.
        // limit 이 작으면 전부 계산해도 칸마다 scatterKey 가 작은(= sample_bucket 이 작은) 가게가 먼저라 결과가 같다
        val spread = adapter.findActiveInBbox(bbox, null, 3_000, spreadOverGrid = true)
        val sampled = jdbc.sql("SELECT count(*) FROM restaurant WHERE sample_bucket < 4").query(Int::class.java).single()

        assertEquals(sampled, spread.size)
        assertTrue(spread.all { SpreadGrid.sampleBucket(it.id) < 4 })
    }

    @Test
    fun `표본 단계에서도 limit 이 표본보다 작으면 limit 만큼 채운다`() {
        insertMany(SpreadSample.CAP + 4_000)

        assertEquals(500, adapter.findActiveInBbox(bbox, null, 500, spreadOverGrid = true).size)
    }

    @Test
    fun `표본 밖이라도 리뷰가 있는 가게는 후보에 들어간다`() {
        insertMany(SpreadSample.CAP + 4_000)
        val outside = jdbc.sql("SELECT id FROM restaurant WHERE sample_bucket >= 4 ORDER BY id LIMIT 1").query(Long::class.java).single()
        jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count, rating_avg) VALUES (:id, 2, 4.5)").param("id", outside).update()

        val spread = adapter.findActiveInBbox(bbox, null, 3_000, spreadOverGrid = true)

        assertEquals(outside, spread.first().id)
        assertEquals(1, spread.count { SpreadGrid.sampleBucket(it.id) >= 4 })
    }
}
