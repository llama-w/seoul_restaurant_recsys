package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.domain.AreaKind
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.annotation.Import
import org.springframework.jdbc.core.simple.JdbcClient
import javax.sql.DataSource
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

@SpringBootTest
@Import(TestcontainersConfig::class)
class LocationSearchPersistenceAdapterTest {

    @Autowired
    lateinit var adapter: LocationSearchPersistenceAdapter

    @Autowired
    lateinit var jdbc: JdbcClient

    @Autowired
    lateinit var dataSource: DataSource

    @BeforeEach
    fun cleanUp() {
        jdbc.sql("TRUNCATE restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
    }

    private var seq = 0

    private fun insert(
        name: String,
        road: String = "서울특별시 중구 세종대로 110",
        jibun: String = "서울특별시 중구 태평로1가 31",
        lat: Double = 37.5665,
        lng: Double = 126.978,
        active: Boolean = true,
        reviewCount: Int? = null,
    ): Long {
        val id = jdbc.sql(
            """
            INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active, road_address, jibun_address)
            VALUES ('test', :sourceId, :name, 'KOREAN', ST_SetSRID(ST_MakePoint(:lng, :lat), 4326), :active, :road, :jibun)
            RETURNING id
            """.trimIndent()
        )
            .param("sourceId", "s${seq++}")
            .param("name", name)
            .param("lng", lng)
            .param("lat", lat)
            .param("active", active)
            .param("road", road)
            .param("jibun", jibun)
            .query(Long::class.java)
            .single()
        if (reviewCount != null) {
            jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count) VALUES (:id, :count)")
                .param("id", id)
                .param("count", reviewCount)
                .update()
        }
        return id
    }

    @Test
    fun `Flyway가 pg_trgm과 이름 도로명 지번 GIN 인덱스를 만든다`() {
        val indexes = jdbc.sql("SELECT indexname FROM pg_indexes WHERE tablename = 'restaurant'")
            .query(String::class.java).list()

        assertTrue(indexes.containsAll(listOf("idx_restaurant_name_trgm", "idx_restaurant_road_address_trgm", "idx_restaurant_jibun_address_trgm")))
    }

    @Test
    fun `역 이름이 든 가게 수와 좌표 중앙값`() {
        insert("강남역 A", lat = 37.1, lng = 127.1)
        insert("강남역 B", lat = 37.2, lng = 127.3)
        insert("강남역 C", lat = 37.9, lng = 127.2)
        insert("강남역 닫음", active = false)
        insert("역삼 D")

        val cluster = adapter.findStationCluster("강남역")

        assertEquals(3, cluster.count)
        assertEquals(37.2, cluster.lat, 1e-9)
        assertEquals(127.2, cluster.lng, 1e-9)
    }

    @Test
    fun `동과 도로명이 검색어로 시작하면 구 단위로 묶는다`() {
        insert("a", road = "서울특별시 중구 을지로 1", jibun = "서울특별시 중구 을지로3가 1")
        insert("b", road = "서울특별시 중구 을지로 2", jibun = "서울특별시 중구 을지로3가 2")
        insert("c", road = "서울특별시 중구 삼일대로 3", jibun = "서울특별시 중구 을지로2가 3")
        insert("d", road = "서울특별시 중구 신을지로 3", jibun = "서울특별시 중구 신당동 3")

        val groups = adapter.findAreaGroups("을지로").associate { it.title to (it.kind to it.count) }

        assertEquals(
            mapOf(
                "중구 을지로" to (AreaKind.ROAD to 2),
                "중구 을지로3가" to (AreaKind.DONG to 2),
                "중구 을지로2가" to (AreaKind.DONG to 1),
            ),
            groups,
        )
    }

    @Test
    fun `구 동을 이어 쓴 것과 구 이름도 찾는다`() {
        insert("a", road = "서울특별시 강남구 테헤란로 1", jibun = "서울특별시 강남구 역삼동 1")
        insert("b", road = "서울특별시 마포구 양화로 1", jibun = "서울특별시 마포구 서교동 1")

        assertEquals(listOf("강남구 역삼동"), adapter.findAreaGroups("강남구 역삼동").map { it.title })
        assertTrue(adapter.findAreaGroups("마포구").any { it.kind == AreaKind.GU && it.title == "마포구" && it.count == 1 })
    }

    @Test
    fun `역 이름이 든 가게 중 중앙값 2km 안에 있는 수를 센다`() {
        insert("수원역 A", lat = 37.2660, lng = 127.0000)
        insert("수원역 B", lat = 37.2665, lng = 127.0010)
        insert("수원역 C", lat = 37.2670, lng = 127.0020)
        insert("수원역 D", lat = 37.5000, lng = 127.3000)

        val cluster = adapter.findStationCluster("수원역")

        assertEquals(4, cluster.count)
        assertEquals(3, cluster.nearby)
    }

    private fun insertCapitalArea() {
        insert("a", road = "경기도 성남시 분당구 정자일로 95", jibun = "경기도 성남시 분당구 정자동 1")
        insert("b", road = "경기도 성남시 분당구 정자일로 96", jibun = "경기도 성남시 분당구 정자동 2")
        insert("c", road = "경기도 성남시 분당구 황새울로 1", jibun = "경기도 성남시 분당구 서현동 1")
        insert("d", road = "경기도 수원시 장안구 정자로 1", jibun = "경기도 수원시 장안구 정자동 1")
        insert("e", road = "경기도 수원시 팔달구 덕영대로 924", jibun = "경기도 수원시 팔달구 매산로1가 1")
        insert("f", road = "경기도 가평군 가평읍 가화로 10", jibun = "경기도 가평군 가평읍 대곡리 1")
        insert("g", road = "경기도 군포시 금산로 65", jibun = "경기도 군포시 당동 777")
        insert("h", road = "인천광역시 부평구 부평대로 1", jibun = "인천광역시 부평구 부평동 1")
        insert("i", road = "인천광역시 중구 신포로 1", jibun = "인천광역시 중구 신흥동 1")
        insert("j", road = "인천광역시 강화군 강화읍 강화대로 1", jibun = "인천광역시 강화군 강화읍 관청리 1")
        insert("k", road = "서울특별시 중구 을지로 1", jibun = "서울특별시 중구 을지로3가 1")
        insert("l", road = "경기도 성남시 수정구 수정로 1", jibun = "경기도 성남시 수정구 신흥동 1")
    }

    private fun areas(text: String) = adapter.findAreaGroups(text).map { Triple(it.kind, it.title, it.count) }

    @Test
    fun `시 군 이름은 시 군을 빼고 써도 시 군 묶음으로 찾는다`() {
        insertCapitalArea()

        assertTrue(Triple(AreaKind.SI, "수원시", 2) in areas("수원시"))
        assertTrue(Triple(AreaKind.SI, "수원시", 2) in areas("수원"))
        assertTrue(Triple(AreaKind.SI, "가평군", 1) in areas("가평군"))
        assertTrue(Triple(AreaKind.SI, "인천 강화군", 1) in areas("강화군"))
    }

    @Test
    fun `구는 시를 붙인 제목으로 묶고 시 구를 이어 써도 찾는다`() {
        insertCapitalArea()

        assertTrue(Triple(AreaKind.GU, "성남시 분당구", 3) in areas("분당구"))
        assertTrue(Triple(AreaKind.GU, "성남시 분당구", 3) in areas("성남시 분당구"))
        assertTrue(Triple(AreaKind.GU, "인천 부평구", 1) in areas("부평구"))
    }

    @Test
    fun `동 읍 면은 상위 지역을 붙인 제목으로 묶고 같은 이름은 지역별로 나눈다`() {
        insertCapitalArea()

        assertEquals(
            listOf(Triple(AreaKind.DONG, "성남시 분당구 정자동", 2), Triple(AreaKind.DONG, "수원시 장안구 정자동", 1)),
            areas("정자동"),
        )
        assertEquals(listOf(Triple(AreaKind.DONG, "성남시 분당구 정자동", 2)), areas("분당구 정자동"))
        assertEquals(listOf(Triple(AreaKind.DONG, "가평군 가평읍", 1)), areas("가평읍"))
        assertEquals(listOf(Triple(AreaKind.DONG, "군포시 당동", 1)), areas("당동"))
        assertEquals(
            setOf("성남시 수정구 신흥동", "인천 중구 신흥동"),
            areas("신흥동").map { it.second }.toSet(),
        )
    }

    @Test
    fun `같은 이름의 구는 서울은 그대로 인천은 인천을 붙여 나눈다`() {
        insertCapitalArea()

        val gus = areas("중구").filter { it.first == AreaKind.GU }

        assertEquals(setOf("중구", "인천 중구"), gus.map { it.second }.toSet())
    }

    @Test
    fun `도로명은 읍 면을 건너뛰고 시 구를 붙인 제목으로 묶는다`() {
        insertCapitalArea()

        assertEquals(listOf(Triple(AreaKind.ROAD, "성남시 분당구 정자일로", 2)), areas("정자일로"))
        assertEquals(listOf(Triple(AreaKind.ROAD, "가평군 가화로", 1)), areas("가화로"))
        assertEquals(listOf(Triple(AreaKind.ROAD, "인천 부평구 부평대로", 1)), areas("부평대로"))
        assertEquals(listOf(Triple(AreaKind.ROAD, "중구 을지로", 1), Triple(AreaKind.DONG, "중구 을지로3가", 1)), areas("을지로"))
    }

    @Test
    fun `주소는 번지 끝이 맞아야 하고 같은 주소는 하나로 묶는다`() {
        insert("a", road = "서울특별시 강남구 강남대로 396")
        insert("b", road = "서울특별시 강남구 강남대로 396")
        insert("c", road = "서울특별시 강남구 강남대로 39")
        insert("d", road = "서울특별시 강남구 강남대로 39-1")

        val by396 = adapter.findAddressGroups("강남대로 396")
        val by39 = adapter.findAddressGroups("강남대로 39").map { it.address }

        assertEquals(listOf("서울특별시 강남구 강남대로 396" to 2), by396.map { it.address to it.count })
        assertEquals(setOf("서울특별시 강남구 강남대로 39", "서울특별시 강남구 강남대로 39-1"), by39.toSet())
    }

    @Test
    fun `지번 주소로도 찾는다`() {
        insert("a", jibun = "서울특별시 강남구 역삼동 825-1")

        assertEquals(listOf("서울특별시 강남구 역삼동 825-1"), adapter.findAddressGroups("역삼동 825").map { it.address })
    }

    @Test
    fun `가게는 이름 같음 시작함 포함 순 같으면 리뷰 많은 순 id 순`() {
        val contains = insert("맛있는 국밥", reviewCount = 100)
        val prefixFew = insert("국밥집", reviewCount = 1)
        val prefixMany = insert("국밥천국", reviewCount = 50)
        val exact = insert("국밥")
        val tieA = insert("옛날국밥", reviewCount = 3)
        val tieB = insert("시장국밥", reviewCount = 3)

        val ids = adapter.findPlacesByName("국밥", 10).map { it.id }

        assertEquals(listOf(exact, prefixMany, prefixFew, contains, tieA, tieB), ids)
    }

    @Test
    fun `가게 결과에 상세에 필요한 값을 싣고 limit만큼만`() {
        insert("국밥 하나", road = "서울특별시 중구 세종대로 1", lat = 37.5, lng = 127.0, reviewCount = 7)
        repeat(3) { insert("국밥$it") }

        val places = adapter.findPlacesByName("국밥", 2)

        assertEquals(2, places.size)
        val first = adapter.findPlacesByName("국밥 하나", 1).single()
        assertEquals("KOREAN", first.category)
        assertEquals("서울특별시 중구 세종대로 1", first.roadAddress)
        assertEquals(7, first.reviewCount)
        assertEquals(37.5, first.lat, 1e-9)
    }

    @Test
    fun `퍼센트 밑줄 역슬래시는 글자 그대로 찾는다`() {
        insert("100% 국밥")
        insert("1000 국밥")
        insert("a_b 식당")
        insert("axb 식당")
        insert("a\\b 식당")

        assertEquals(listOf("100% 국밥"), adapter.findPlacesByName("0%", 10).map { it.name })
        assertEquals(listOf("a_b 식당"), adapter.findPlacesByName("a_", 10).map { it.name })
        assertEquals(listOf("a\\b 식당"), adapter.findPlacesByName("a\\", 10).map { it.name })
        assertTrue(adapter.findPlacesByName("%%", 10).isEmpty())
    }

    @Test
    fun `따옴표나 이모지 검색어도 오류 없이 빈 결과`() {
        insert("국밥")

        listOf("'; drop table restaurant; --", "🍜🍜").forEach {
            assertTrue(adapter.findPlacesByName(it, 10).isEmpty())
            assertTrue(adapter.findAreaGroups(it).isEmpty())
            assertTrue(adapter.findAddressGroups(it).isEmpty())
            assertEquals(0, adapter.findStationCluster(it).count)
        }
        assertEquals(1, adapter.findPlacesByName("국밥", 10).size)
    }

    @Test
    fun `비활성 음식점만 일치하면 아무것도 없다`() {
        insert("강남역 닫은집", road = "서울특별시 강남구 강남대로 396", jibun = "서울특별시 강남구 역삼동 1", active = false)

        assertTrue(adapter.findPlacesByName("닫은집", 10).isEmpty())
        assertTrue(adapter.findAreaGroups("역삼동").isEmpty())
        assertTrue(adapter.findAddressGroups("강남대로 396").isEmpty())
        assertEquals(0, adapter.findStationCluster("강남역").count)
    }

    // ---- 2자 검색어 인덱스 (spec/features/place-search-bigram.md) ----

    private fun textArray(sql: String): List<String> =
        jdbc.sql(sql).query { rs, _ -> (rs.getArray(1).array as Array<*>).map { it as String } }.single()

    @Test
    fun `bigrams 는 모든 2글자 조각, 짧은 문자열은 빈 배열`() {
        assertEquals(listOf("국밥", "밥집"), textArray("SELECT bigrams('국밥집')"))
        assertEquals(emptyList(), textArray("SELECT bigrams('국')"))
        assertEquals(emptyList(), textArray("SELECT bigrams('')"))
    }

    @Test
    fun `word_prefixes2 는 공백으로 나눈 2글자 이상 단어의 앞 2글자`() {
        assertEquals(
            listOf("강남", "서울", "역삼").sorted(),
            textArray("SELECT word_prefixes2('서울특별시  강남구 역삼동 1')").sorted(),
        )
        assertEquals(emptyList(), textArray("SELECT word_prefixes2('')"))
    }

    @Test
    fun `Flyway가 2자 검색어 인덱스 3개를 만든다`() {
        val indexes = jdbc.sql("SELECT indexname FROM pg_indexes WHERE tablename = 'restaurant'")
            .query(String::class.java).list()

        assertTrue(indexes.containsAll(listOf("idx_restaurant_name_bigram", "idx_restaurant_jibun_prefix2", "idx_restaurant_road_prefix2")), indexes.toString())
    }

    @Test
    fun `2자 가게 이름 검색은 가운데 포함도 찾고 순서 규칙은 같다`() {
        insert("할매순대국밥", reviewCount = 3)
        insert("국밥집")
        insert("순대")
        insert("국밥")

        assertEquals(listOf("국밥", "국밥집", "할매순대국밥"), adapter.findPlacesByName("국밥", 10).map { it.name })
    }

    @Test
    fun `2자 검색어의 퍼센트와 밑줄은 글자 그대로 찾는다`() {
        insert("a%b")
        insert("axb")
        insert("a_c")

        assertEquals(listOf("a%b"), adapter.findPlacesByName("a%", 10).map { it.name })
        assertEquals(listOf("a_c"), adapter.findPlacesByName("a_", 10).map { it.name })
    }

    @Test
    fun `2자 역 검색은 이름 2글자 조각으로 가게를 센다`() {
        repeat(3) { insert("서역 맛집 $it") }
        insert("남서역")

        assertEquals(4, adapter.findStationCluster("서역").count)
    }

    @Test
    fun `2자 지역 검색은 동 구 도로명 묶음을 지금처럼 낸다`() {
        insert("A", jibun = "서울특별시 강남구 역삼동 1", road = "서울특별시 강남구 테헤란로 1")
        insert("B", jibun = "서울특별시 중구 명동2가 1", road = "서울특별시 중구 명동길 1")
        insert("C", jibun = "서울특별시 마포구 서교동 1", road = "서울특별시 마포구 와우산로 1")

        assertTrue(adapter.findAreaGroups("역삼").any { it.kind == AreaKind.DONG && it.title == "강남구 역삼동" })
        assertTrue(adapter.findAreaGroups("중구").any { it.kind == AreaKind.GU && it.title == "중구" })
        assertTrue(adapter.findAreaGroups("와우").any { it.kind == AreaKind.ROAD && it.title == "마포구 와우산로" })
        assertTrue(adapter.findAreaGroups("교동").isEmpty()) // 단어 가운데("서교동")는 지역 묶음이 아니다 (지금과 같음)
    }

    @Test
    fun `2자 검색어에 이모지가 있어도 코드 포인트 2개면 2글자 조각으로 찾는다`() {
        insert("🍜국밥")
        insert("국🍜")

        assertEquals(listOf("🍜국밥"), adapter.findPlacesByName("🍜국", 10).map { it.name })
    }

    @Test
    fun `2자 지역 검색은 시 광역시 읍면 도로명도 지금처럼 낸다`() {
        insert("A", jibun = "경기도 수원시 팔달구 인계동 1", road = "경기도 수원시 팔달구 효원로 1")
        insert("B", jibun = "인천광역시 남동구 구월동 1", road = "인천광역시 남동구 인하로 1")
        insert("C", jibun = "경기도 가평군 가평읍 읍내리 1", road = "경기도 가평군 가평읍 석봉로 1")

        assertTrue(adapter.findAreaGroups("수원").any { it.kind == AreaKind.SI && it.title == "수원시" })
        assertTrue(adapter.findAreaGroups("남동").any { it.kind == AreaKind.DONG && it.title == "인천 남동구 구월동" })
        assertTrue(adapter.findAreaGroups("석봉").any { it.kind == AreaKind.ROAD && it.title == "가평군 석봉로" })
        assertTrue(adapter.findAreaGroups("팔달").any { it.kind == AreaKind.DONG && it.title.startsWith("수원시 팔달구") })
    }

    /** 순차 스캔을 끈 한 연결에서 실행 계획을 읽는다. 작은 테스트 표에서도 인덱스로 풀 수 있는 조건인지 본다. */
    private fun planOf(sql: String): String = dataSource.connection.use { c ->
        c.createStatement().use { st ->
            st.execute("SET enable_seqscan = off")
            st.executeQuery("EXPLAIN $sql").use { rs -> generateSequence { if (rs.next()) rs.getString(1) else null }.joinToString("\n") }
        }
    }

    @Test
    fun `2자 이름 조건과 지역 조건은 새 인덱스로 풀린다`() {
        insert("국밥")
        val name = planOf("SELECT id FROM restaurant r WHERE r.is_active AND ${nameFilter("r.name", "국밥").replace(":text", "'국밥'").replace(":contains", "'%국밥%'")}")
        val area = planOf("SELECT 1 FROM restaurant WHERE is_active AND ${areaFilter("역삼").replace(":text", "'역삼'").replace(":contains", "'%역삼%'")}")

        assertTrue("idx_restaurant_name_bigram" in name, name)
        assertTrue("idx_restaurant_jibun_prefix2" in area && "idx_restaurant_road_prefix2" in area, area)
    }

    @Test
    fun `3자 이상 검색어 조건은 지금과 같다`() {
        assertEquals("r.name LIKE :contains ESCAPE '\\'", nameFilter("r.name", "국밥집"))
        assertEquals("(jibun_address LIKE :contains ESCAPE '\\' OR road_address LIKE :contains ESCAPE '\\')", areaFilter("역삼동"))
    }

    // 2자 검색어의 LIKE '%..%'는 generic plan 이면 trigram GIN 전체 스캔(실측 300ms)을 탄다. 매번 값으로 계획을 세운다
    @Test
    fun `커넥션은 검색어 값으로 매번 실행 계획을 세운다`() {
        assertEquals("force_custom_plan", jdbc.sql("SHOW plan_cache_mode").query(String::class.java).single())
    }

    // 운영(2 vCPU)에서 지도 추천 쿼리의 JIT 컴파일이 1,056ms 중 479ms였다 (끄면 142ms). place 쿼리는 짧은 OLTP 라 JIT 이득이 없다
    @Test
    fun `커넥션은 JIT 를 끈다`() {
        assertEquals("off", jdbc.sql("SHOW jit").query(String::class.java).single())
    }
}

class EscapeLikeTest {

    @Test
    fun `퍼센트 밑줄 역슬래시 앞에 역슬래시를 붙인다`() {
        assertEquals("100\\% a\\_b c\\\\d", escapeLike("100% a_b c\\d"))
    }

    @Test
    fun `특수문자가 없으면 그대로`() {
        assertEquals("강남대로 396", escapeLike("강남대로 396"))
    }
}
