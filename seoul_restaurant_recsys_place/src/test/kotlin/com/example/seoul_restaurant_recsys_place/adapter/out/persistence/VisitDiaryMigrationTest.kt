package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.TestcontainersConfig
import com.zaxxer.hikari.HikariDataSource
import org.flywaydb.core.Flyway
import org.springframework.beans.factory.annotation.Autowired
import org.springframework.boot.test.context.SpringBootTest
import org.springframework.context.annotation.Import
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.jdbc.datasource.DriverManagerDataSource
import java.time.LocalDate
import javax.sql.DataSource
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse

/** V12가 기존 리뷰를 공개 일기로 옮긴다. 빈 DB에 V11까지 올리고 행을 넣은 뒤 V12를 적용한다. */
@SpringBootTest
@Import(TestcontainersConfig::class)
class VisitDiaryMigrationTest {

    @Autowired
    lateinit var dataSource: DataSource

    @Test
    fun `기존 리뷰는 한국 날짜의 공개 일기가 되고 가게당 1개 제약이 사라진다`() {
        val main = dataSource.unwrap(HikariDataSource::class.java)
        JdbcClient.create(main).sql("DROP DATABASE IF EXISTS v12_check").update()
        JdbcClient.create(main).sql("CREATE DATABASE v12_check").update()
        val target = DriverManagerDataSource(main.jdbcUrl.replaceAfterLast("/", "v12_check"), main.username, main.password)
        val jdbc = JdbcClient.create(target)
        fun flyway(version: String?) = Flyway.configure().dataSource(target).apply { if (version != null) target(version) }.load()

        flyway("11").migrate()
        val place = jdbc.sql(
            """
            INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active)
            VALUES ('test', 'a', 'a', 'KOREAN', ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326), true) RETURNING id
            """.trimIndent()
        ).query(Long::class.java).single()
        jdbc.sql("INSERT INTO review (restaurant_id, user_id, rating, created_at) VALUES (:p, 1, 4, '2026-12-24T16:30:00Z')")
            .param("p", place).update()
        flyway("12").migrate()

        val row = jdbc.sql("SELECT visited_on, visibility FROM review").query { rs, _ -> rs.getObject(1, LocalDate::class.java) to rs.getString(2) }.single()
        assertEquals(LocalDate.of(2026, 12, 25) to "PUBLIC", row)
        jdbc.sql("INSERT INTO review (restaurant_id, user_id, rating, visited_on) VALUES (:p, 1, 5, DATE '2026-12-25')").param("p", place).update()
        assertEquals("PRIVATE", jdbc.sql("SELECT visibility FROM review ORDER BY id DESC LIMIT 1").query(String::class.java).single())
        val indexes = jdbc.sql("SELECT indexname FROM pg_indexes WHERE tablename = 'review'").query(String::class.java).list()
        assertFalse("idx_review_user_created" in indexes)
    }

    @Test
    fun `V13 뒤 review에 visibility 열이 없고 기존 일기는 남는다`() {
        val main = dataSource.unwrap(HikariDataSource::class.java)
        JdbcClient.create(main).sql("DROP DATABASE IF EXISTS v13_check").update()
        JdbcClient.create(main).sql("CREATE DATABASE v13_check").update()
        val target = DriverManagerDataSource(main.jdbcUrl.replaceAfterLast("/", "v13_check"), main.username, main.password)
        val jdbc = JdbcClient.create(target)
        fun flyway(version: String?) = Flyway.configure().dataSource(target).apply { if (version != null) target(version) }.load()

        flyway("12").migrate()
        val place = jdbc.sql(
            """
            INSERT INTO restaurant (source, source_id, name, category_code, geom, is_active)
            VALUES ('test', 'a', 'a', 'KOREAN', ST_SetSRID(ST_MakePoint(127.0, 37.55), 4326), true) RETURNING id
            """.trimIndent()
        ).query(Long::class.java).single()
        jdbc.sql("INSERT INTO review (restaurant_id, user_id, rating, visited_on, visibility) VALUES (:p, 1, 4, DATE '2026-12-01', 'PUBLIC'), (:p, 1, 5, DATE '2026-12-02', 'PRIVATE')")
            .param("p", place).update()
        flyway(null).migrate()

        val columns = jdbc.sql("SELECT count(*) FROM information_schema.columns WHERE table_name = 'review' AND column_name = 'visibility'")
            .query(Int::class.java).single()
        assertEquals(0, columns)
        assertEquals(2, jdbc.sql("SELECT count(*) FROM review").query(Int::class.java).single())
    }
}
