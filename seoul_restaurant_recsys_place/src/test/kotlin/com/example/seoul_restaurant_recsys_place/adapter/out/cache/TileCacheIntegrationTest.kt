package com.example.seoul_restaurant_recsys_place.adapter.out.cache

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.example.seoul_restaurant_recsys_place.application.port.out.TileCacheUnavailableException
import com.example.seoul_restaurant_recsys_place.domain.Tile
import com.example.seoul_restaurant_recsys_place.support.LogCapture
import com.example.seoul_restaurant_recsys_place.support.kv
import org.junit.jupiter.api.BeforeEach
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.beans.factory.annotation.Qualifier
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.boot.webmvc.test.autoconfigure.AutoConfigureMockMvc
import org.springframework.context.annotation.Import
import org.springframework.data.redis.connection.RedisStandaloneConfiguration
import org.springframework.data.redis.connection.lettuce.LettuceClientConfiguration
import org.springframework.data.redis.connection.lettuce.LettuceConnectionFactory
import org.springframework.data.redis.core.StringRedisTemplate
import org.springframework.http.MediaType
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.test.web.servlet.MockMvc
import org.springframework.test.web.servlet.get
import org.springframework.test.web.servlet.post
import org.testcontainers.containers.GenericContainer
import tools.jackson.databind.json.JsonMapper
import java.net.ServerSocket
import java.time.Duration
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue

/** PostGIS + Redis(Testcontainers). 서울시청 타일 z16 (55883, 25378) 안팎에 음식점을 둔다. */
@SpringBootTest
@AutoConfigureMockMvc
@Import(TestcontainersConfig::class)
class TileCacheIntegrationTest {

    @Autowired
    lateinit var mockMvc: MockMvc

    @Autowired
    lateinit var jdbc: JdbcClient

    @Autowired
    lateinit var redis: StringRedisTemplate

    @Autowired
    @Qualifier("redis")
    lateinit var redisContainer: GenericContainer<*>

    @Autowired
    lateinit var jsonMapper: JsonMapper

    private val tile = Tile(16, 55883, 25378)
    private val tileUrl = "/api/v1/places/tiles/16/55883/25378"
    private val key = "place:tile:v1:16:55883:25378"
    private var inside = 0L

    @BeforeEach
    fun fixture() {
        jdbc.sql("TRUNCATE review, restaurant_stat, restaurant RESTART IDENTITY CASCADE").update()
        redis.connectionFactory!!.connection.use { it.serverCommands().flushAll() }
        val bbox = tile.toBoundingBox()
        val midLng = (bbox.minLng + bbox.maxLng) / 2
        val midLat = (bbox.minLat + bbox.maxLat) / 2
        inside = insert("inside-a", midLng, midLat)
        insert("inside-b", midLng + 0.0001, midLat, reviews = 3)
        insert("outside", bbox.maxLng + 0.01, midLat, reviews = 10)
    }

    private fun insert(name: String, lng: Double, lat: Double, reviews: Int? = null): Long {
        val id = jdbc.sql(
            """
            INSERT INTO restaurant (source, source_id, name, category_code, geom)
            VALUES ('test', :name, :name, 'KOREAN', ST_SetSRID(ST_MakePoint(:lng, :lat), 4326))
            RETURNING id
            """.trimIndent()
        )
            .param("name", name)
            .param("lng", lng)
            .param("lat", lat)
            .query(Long::class.java)
            .single()
        if (reviews != null) {
            jdbc.sql("INSERT INTO restaurant_stat (restaurant_id, review_count, rating_avg) VALUES (:id, :n, 4.0)")
                .param("id", id)
                .param("n", reviews)
                .update()
        }
        return id
    }

    private fun getTile() = mockMvc.get(tileUrl).andReturn().response

    private fun ids(body: String): List<Long> =
        jsonMapper.readTree(body).get("result").get("items").iterator().asSequence().map { it.get("id").longValue() }.toList()

    @Test
    fun `같은 타일 두 번이면 MISS 다음 HIT, 본문이 같고 TTL은 600초 이내`() {
        val first = getTile()
        val second = getTile()

        assertEquals("MISS", first.getHeader("X-Cache"))
        assertEquals("HIT", second.getHeader("X-Cache"))
        assertEquals(first.contentAsString, second.contentAsString)
        val ttl = redis.getExpire(key)
        assertTrue(ttl in 1..600, "ttl=$ttl")
        // 타일 밖 음식점은 없고, 인기순이라 리뷰 3개인 inside-b 가 먼저
        assertEquals(listOf(inside + 1, inside), ids(first.contentAsString))
    }

    @Test
    fun `캐시된 타일 안 음식점에 리뷰를 남기면 다시 MISS이고 reviewCount가 1 늘어 있다`() {
        getTile()
        assertEquals("HIT", getTile().getHeader("X-Cache"))
        // 다른 줌 레벨 키도 미리 채워 둔다
        val bbox = tile.toBoundingBox()
        val targets = Tile.invalidationTargets((bbox.minLng + bbox.maxLng) / 2, (bbox.minLat + bbox.maxLat) / 2)
        targets.forEach { mockMvc.get("/api/v1/places/tiles/${it.z}/${it.x}/${it.y}") }
        targets.forEach { assertEquals(true, redis.hasKey("place:tile:v1:${it.z}:${it.x}:${it.y}")) }

        mockMvc.post("/api/v1/places/$inside/reviews") {
            header("X-User-Id", "42")
            contentType = MediaType.APPLICATION_JSON
            content = """{"rating":5}"""
        }.andExpect { status { isCreated() } }

        // z 13~18 대상 키 6개가 모두 지워졌다
        targets.forEach { assertEquals(false, redis.hasKey("place:tile:v1:${it.z}:${it.x}:${it.y}"), "$it") }
        val after = getTile()
        assertEquals("MISS", after.getHeader("X-Cache"))
        val item = jsonMapper.readTree(after.contentAsString).get("result").get("items")
            .iterator().asSequence().first { it.get("id").longValue() == inside }
        assertEquals(1, item.get("reviewCount").intValue())
    }

    @Test
    fun `Redis가 응답하지 않으면 200, BYPASS이고 타임아웃 안에 DB 결과로 응답한다`() {
        getTile() // 연결을 먼저 맺어 둔다
        val docker = redisContainer.dockerClient
        docker.pauseContainerCmd(redisContainer.containerId).exec()
        try {
            val started = System.nanoTime()
            val response = getTile()
            val elapsed = Duration.ofNanos(System.nanoTime() - started)

            assertEquals(200, response.status)
            assertEquals("BYPASS", response.getHeader("X-Cache"))
            assertEquals(2, ids(response.contentAsString).size)
            println("BYPASS (paused redis) took ${elapsed.toMillis()} ms")
            assertTrue(elapsed < Duration.ofMillis(1000), "took $elapsed")
        } finally {
            docker.unpauseContainerCmd(redisContainer.containerId).exec()
        }
    }

    @Test
    fun `Redis에 연결할 수 없으면 어댑터가 빠르게 TileCacheUnavailableException을 던진다`() {
        val closedPort = ServerSocket(0).use { it.localPort }
        val factory = LettuceConnectionFactory(
            RedisStandaloneConfiguration("127.0.0.1", closedPort),
            LettuceClientConfiguration.builder().commandTimeout(Duration.ofMillis(200)).build(),
        )
        factory.afterPropertiesSet()
        factory.start()
        try {
            val adapter = RedisTileCacheAdapter(StringRedisTemplate(factory), jsonMapper)
            val started = System.nanoTime()
            LogCapture(RedisTileCacheAdapter::class.java).use { logs ->
                assertFailsWith<TileCacheUnavailableException> { adapter.get(tile) }
                val warn = logs.withMessage("tile cache unavailable").single()
                assertEquals("WARN", warn.level.toString())
                assertEquals("get", warn.kv("operation"))
                assertTrue((warn.kv("reason") as String).isNotBlank())
            }
            val elapsed = Duration.ofNanos(System.nanoTime() - started)
            println("connection refused took ${elapsed.toMillis()} ms")
            assertTrue(elapsed < Duration.ofMillis(1000), "took $elapsed")
        } finally {
            factory.destroy()
        }
    }

    @Test
    fun `bbox 조회에 타일 bbox와 limit 100을 주면 타일 조회와 같은 음식점, 같은 순서`() {
        val bbox = tile.toBoundingBox()
        val bboxIds = ids(
            mockMvc.get("/api/v1/places?bbox=${bbox.minLng},${bbox.minLat},${bbox.maxLng},${bbox.maxLat}&limit=100")
                .andReturn().response.contentAsString
        )

        assertEquals(bboxIds, ids(getTile().contentAsString))
    }
}
