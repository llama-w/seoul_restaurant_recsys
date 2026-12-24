package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.PublicListNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.PublicListPort
import com.example.seoul_restaurant_recsys_place.domain.PopularTitle
import com.example.seoul_restaurant_recsys_place.domain.PublicList
import com.example.seoul_restaurant_recsys_place.domain.PublicListCursor
import com.example.seoul_restaurant_recsys_place.domain.PublicListDetail
import com.example.seoul_restaurant_recsys_place.domain.PublicListSort
import com.example.seoul_restaurant_recsys_place.domain.PublicLists
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository
import org.springframework.transaction.annotation.Transactional
import java.sql.ResultSet
import java.time.OffsetDateTime
import java.time.ZoneOffset

/**
 * bookmark_folder 의 공개 폴더와 folder_like, folder_report (V9).
 * SQL 인 이유: 좋아요·신고 집계를 정렬과 keyset 페이징에 같이 써야 한다.
 */
@Repository
class PublicListPersistenceAdapter(
    private val jdbc: JdbcClient,
) : PublicListPort {

    private companion object {
        /** 카드의 대표 업종 그림 수. */
        const val CATEGORY_PREVIEW = 3

        /** 둘러보기·프로필에 보이는 폴더 `f`. */
        val VISIBLE = """
            f.visibility = 'PUBLIC'
            AND (SELECT count(*) FROM folder_report p WHERE p.folder_id = f.id) < ${PublicLists.REPORT_HIDE_COUNT}
            AND EXISTS (SELECT 1 FROM bookmark_folder_item i
                        JOIN restaurant r ON r.id = i.restaurant_id AND r.is_active
                        WHERE i.folder_id = f.id)
        """.trimIndent()
    }

    override fun findPage(sort: PublicListSort, after: PublicListCursor?, limit: Int): List<PublicList> {
        val key = when (sort) {
            PublicListSort.POPULAR -> listOf("like_count", "created_at", "id")
            PublicListSort.RECENT -> listOf("created_at", "id")
        }
        val params = mutableMapOf<String, Any>()
        val afterCursor = after?.let {
            params["created_at"] = OffsetDateTime.ofInstant(it.createdAt, ZoneOffset.UTC)
            params["id"] = it.folderId
            if (sort == PublicListSort.POPULAR) params["like_count"] = it.likeCount
            "(${key.joinToString()}) < (${key.joinToString { column -> ":$column" }})"
        } ?: "true"
        return select(VISIBLE, params, afterCursor, key.joinToString { "$it DESC" }, limit)
    }

    override fun findByOwner(ownerId: Long): List<PublicList> =
        select("f.user_id = :owner AND $VISIBLE", mapOf("owner" to ownerId))

    override fun findDetail(folderId: Long, viewerId: Long?): PublicListDetail {
        val list = select("f.id = :f AND f.visibility = 'PUBLIC'", mapOf("f" to folderId)).singleOrNull()
            ?: throw PublicListNotFoundException(folderId)
        val liked = viewerId != null && exists(
            "SELECT 1 FROM folder_like WHERE folder_id = :f AND user_id = :u",
            mapOf("f" to folderId, "u" to viewerId),
        )
        return PublicListDetail(list, jdbc.activeFolderPlaces(folderId), liked)
    }

    @Transactional
    override fun like(userId: Long, folderId: Long): Int {
        jdbc.requireNotDeleted(userId)
        PublicLists.checkCanLike(lockPublicFolder(folderId), userId)
        write("INSERT INTO folder_like (folder_id, user_id) VALUES (:f, :u) ON CONFLICT DO NOTHING", folderId, userId)
        return likeCount(folderId)
    }

    @Transactional
    override fun unlike(userId: Long, folderId: Long): Int {
        jdbc.requireNotDeleted(userId)
        PublicLists.checkCanLike(lockPublicFolder(folderId), userId)
        write("DELETE FROM folder_like WHERE folder_id = :f AND user_id = :u", folderId, userId)
        return likeCount(folderId)
    }

    @Transactional
    override fun report(userId: Long, folderId: Long, reason: String?) {
        jdbc.requireNotDeleted(userId)
        lockPublicFolder(folderId)
        jdbc.sql(
            "INSERT INTO folder_report (folder_id, user_id, reason) VALUES (:f, :u, :reason) ON CONFLICT DO NOTHING"
        )
            .param("f", folderId)
            .param("u", userId)
            .param("reason", reason)
            .update()
    }

    override fun isWeeklyTop(ownerId: Long): Boolean = exists(
        """
        SELECT 1 FROM (
            SELECT f.user_id
            FROM folder_like l
            JOIN bookmark_folder f ON f.id = l.folder_id
            WHERE l.created_at >= now() - make_interval(days => ${PopularTitle.WEEKLY_DAYS})
              AND $VISIBLE
            GROUP BY f.user_id
            HAVING count(*) >= ${PopularTitle.WEEKLY_MIN_LIKES}
            ORDER BY count(*) DESC, f.user_id
            LIMIT ${PopularTitle.WEEKLY_TOP_SIZE}
        ) top
        WHERE top.user_id = :u
        """.trimIndent(),
        mapOf("u" to ownerId),
    )

    /** 가게 수와 업종은 잘라 낸 쪽에 대해서만 센다. */
    private fun select(
        where: String,
        params: Map<String, Any>,
        after: String = "true",
        order: String = "created_at DESC, id DESC",
        limit: Int? = null,
    ): List<PublicList> =
        jdbc.sql(
            """
            SELECT page.*, places.place_count, places.categories
            FROM (
                SELECT *
                FROM (
                    SELECT f.id,
                           f.user_id,
                           f.name,
                           f.emoji,
                           f.created_at,
                           (SELECT count(*) FROM folder_like l WHERE l.folder_id = f.id) AS like_count
                    FROM bookmark_folder f
                    WHERE $where
                ) found
                WHERE $after
                ORDER BY $order
                ${limit?.let { "LIMIT $it" }.orEmpty()}
            ) page
            CROSS JOIN LATERAL (
                SELECT count(*) AS place_count,
                       array_agg(r.category_code ORDER BY i.created_at DESC, i.restaurant_id DESC) AS categories
                FROM bookmark_folder_item i
                JOIN restaurant r ON r.id = i.restaurant_id AND r.is_active
                WHERE i.folder_id = page.id
            ) places
            ORDER BY $order
            """.trimIndent()
        )
            .params(params)
            .query { rs, _ -> rs.toPublicList() }
            .list()

    private fun ResultSet.toPublicList() = PublicList(
        folderId = getLong("id"),
        ownerId = getLong("user_id"),
        name = getString("name"),
        emoji = getString("emoji"),
        likeCount = getInt("like_count"),
        placeCount = getInt("place_count"),
        categories = (getArray("categories")?.array as Array<*>?)?.take(CATEGORY_PREVIEW)?.map { it as String }.orEmpty(),
        createdAt = getObject("created_at", OffsetDateTime::class.java).toInstant(),
    )

    /** 주인 id. 트랜잭션이 끝날 때까지 비공개 전환과 삭제가 기다린다. */
    private fun lockPublicFolder(folderId: Long): Long =
        jdbc.sql("SELECT user_id FROM bookmark_folder WHERE id = :f AND visibility = 'PUBLIC' FOR SHARE")
            .param("f", folderId)
            .query(Long::class.java)
            .optional()
            .orElseThrow { PublicListNotFoundException(folderId) }

    private fun write(sql: String, folderId: Long, userId: Long) {
        jdbc.sql(sql).param("f", folderId).param("u", userId).update()
    }

    private fun likeCount(folderId: Long): Int =
        jdbc.sql("SELECT count(*) FROM folder_like WHERE folder_id = :f")
            .param("f", folderId)
            .query(Int::class.java)
            .single()

    private fun exists(query: String, params: Map<String, Any>): Boolean =
        jdbc.sql("SELECT EXISTS ($query)").params(params).query(Boolean::class.java).single()
}
