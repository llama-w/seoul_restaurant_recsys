package com.example.seoul_restaurant_recsys_place.adapter.out.persistence

import com.example.seoul_restaurant_recsys_place.application.port.out.BookmarkFolderNotFoundException
import com.example.seoul_restaurant_recsys_place.application.port.out.BookmarkFolderPort
import com.example.seoul_restaurant_recsys_place.application.port.out.DuplicateFolderNameException
import com.example.seoul_restaurant_recsys_place.domain.BookmarkFolder
import com.example.seoul_restaurant_recsys_place.domain.BookmarkFolderChange
import com.example.seoul_restaurant_recsys_place.domain.BookmarkFolders
import com.example.seoul_restaurant_recsys_place.domain.FolderVisibility
import com.example.seoul_restaurant_recsys_place.domain.NewBookmarkFolder
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary
import org.springframework.dao.DuplicateKeyException
import org.springframework.jdbc.core.simple.JdbcClient
import org.springframework.stereotype.Repository
import org.springframework.transaction.annotation.Transactional
import java.sql.ResultSet

/** bookmark_folder, bookmark_folder_item 테이블 (V8). 쓰기는 유저별 advisory lock 안에서 한다. */
@Repository
class BookmarkFolderPersistenceAdapter(
    private val jdbc: JdbcClient,
) : BookmarkFolderPort {

    private companion object {
        /** 목록의 대표 업종 그림 수. */
        const val CATEGORY_PREVIEW = 3
    }

    override fun findAll(userId: Long): List<BookmarkFolder> = find(userId, folderId = null)

    @Transactional
    override fun create(userId: Long, folder: NewBookmarkFolder): BookmarkFolder {
        jdbc.lockBookmarks(userId)
        val count = jdbc.sql("SELECT count(*) FROM bookmark_folder WHERE user_id = :u")
            .param("u", userId)
            .query(Int::class.java)
            .single()
        BookmarkFolders.checkCanCreate(count)
        val id = rejectingDuplicateName {
            jdbc.sql(
                "INSERT INTO bookmark_folder (user_id, name, emoji, visibility) VALUES (:u, :name, :emoji, :visibility) RETURNING id"
            )
                .param("u", userId)
                .param("name", folder.name)
                .param("emoji", folder.emoji)
                .param("visibility", folder.visibility.name)
                .query(Long::class.java)
                .single()
        }
        return get(userId, id)
    }

    @Transactional
    override fun update(userId: Long, folderId: Long, change: BookmarkFolderChange): BookmarkFolder {
        jdbc.lockBookmarks(userId)
        requireOwned(userId, folderId)
        if (change.name != null || change.emoji != null || change.visibility != null) {
            rejectingDuplicateName {
                jdbc.sql(
                    """
                    UPDATE bookmark_folder
                    SET name = COALESCE(CAST(:name AS varchar), name),
                        emoji = COALESCE(CAST(:emoji AS varchar), emoji),
                        visibility = COALESCE(CAST(:visibility AS varchar), visibility),
                        updated_at = now()
                    WHERE id = :f
                    """.trimIndent()
                )
                    .param("name", change.name)
                    .param("emoji", change.emoji)
                    .param("visibility", change.visibility?.name)
                    .param("f", folderId)
                    .update()
            }
        }
        return get(userId, folderId)
    }

    @Transactional
    override fun delete(userId: Long, folderId: Long) {
        jdbc.lockBookmarks(userId)
        val deleted = jdbc.sql("DELETE FROM bookmark_folder WHERE id = :f AND user_id = :u")
            .param("f", folderId)
            .param("u", userId)
            .update()
        if (deleted == 0) throw BookmarkFolderNotFoundException(folderId)
    }

    // 한 폴더는 500곳까지라 (folder_id, restaurant_id) PK 로 읽고 정렬한다
    override fun findActivePlaces(userId: Long, folderId: Long): List<PlaceSummary> {
        requireOwned(userId, folderId)
        return jdbc.sql(
            """
            SELECT r.id,
                   r.name,
                   r.category_code,
                   ST_Y(r.geom) AS lat,
                   ST_X(r.geom) AS lng,
                   COALESCE(s.review_count, 0) AS review_count,
                   s.rating_avg,
                   r.road_address,
                   r.raw_category
            FROM bookmark_folder_item i
            JOIN restaurant r ON r.id = i.restaurant_id
            LEFT JOIN restaurant_stat s ON s.restaurant_id = r.id
            WHERE i.folder_id = :f
              AND r.is_active
            ORDER BY i.created_at DESC, i.restaurant_id DESC
            """.trimIndent()
        )
            .param("f", folderId)
            .query { rs, _ -> rs.toPlaceSummary() }
            .list()
    }

    @Transactional
    override fun addPlace(userId: Long, folderId: Long, restaurantId: Long) {
        jdbc.lockBookmarks(userId)
        requireOwned(userId, folderId)
        jdbc.saveBookmark(userId, restaurantId) // 아래에서 상한에 걸리면 함께 롤백된다
        val (alreadyIn, placeCount) = jdbc.sql(
            """
            SELECT EXISTS (SELECT 1 FROM bookmark_folder_item WHERE folder_id = :f AND restaurant_id = :r) AS present,
                   (SELECT count(*) FROM bookmark_folder_item WHERE folder_id = :f) AS place_count
            """.trimIndent()
        )
            .param("f", folderId)
            .param("r", restaurantId)
            .query { rs, _ -> rs.getBoolean("present") to rs.getInt("place_count") }
            .single()
        BookmarkFolders.checkCanAddPlace(alreadyIn, placeCount)
        if (alreadyIn) return
        jdbc.sql("INSERT INTO bookmark_folder_item (folder_id, restaurant_id) VALUES (:f, :r)")
            .param("f", folderId)
            .param("r", restaurantId)
            .update()
        touch(folderId)
    }

    @Transactional
    override fun removePlace(userId: Long, folderId: Long, restaurantId: Long) {
        jdbc.lockBookmarks(userId)
        requireOwned(userId, folderId)
        val removed = jdbc.sql("DELETE FROM bookmark_folder_item WHERE folder_id = :f AND restaurant_id = :r")
            .param("f", folderId)
            .param("r", restaurantId)
            .update()
        if (removed > 0) touch(folderId)
    }

    override fun findFolderIds(userId: Long, restaurantId: Long): List<Long> =
        jdbc.sql(
            """
            SELECT f.id
            FROM bookmark_folder f
            JOIN bookmark_folder_item i ON i.folder_id = f.id AND i.restaurant_id = :r
            WHERE f.user_id = :u
            ORDER BY f.id
            """.trimIndent()
        )
            .param("u", userId)
            .param("r", restaurantId)
            .query { rs, _ -> rs.getLong("id") }
            .list()

    private fun get(userId: Long, folderId: Long): BookmarkFolder =
        find(userId, folderId).singleOrNull() ?: throw BookmarkFolderNotFoundException(folderId)

    // 폴더 50개, 폴더당 500곳이 상한이라 목록 한 번에 집계한다 (폴더별 쿼리 없음)
    private fun find(userId: Long, folderId: Long?): List<BookmarkFolder> =
        jdbc.sql(
            """
            SELECT f.id,
                   f.name,
                   f.emoji,
                   f.visibility,
                   count(r.id) AS place_count,
                   array_agg(r.category_code ORDER BY i.created_at DESC, i.restaurant_id DESC)
                       FILTER (WHERE r.id IS NOT NULL) AS categories
            FROM bookmark_folder f
            LEFT JOIN bookmark_folder_item i ON i.folder_id = f.id
            LEFT JOIN restaurant r ON r.id = i.restaurant_id AND r.is_active
            WHERE f.user_id = :u
              AND (CAST(:f AS bigint) IS NULL OR f.id = :f)
            GROUP BY f.id
            ORDER BY f.updated_at DESC, f.id DESC
            """.trimIndent()
        )
            .param("u", userId)
            .param("f", folderId)
            .query { rs, _ -> rs.toFolder() }
            .list()

    private fun ResultSet.toFolder() = BookmarkFolder(
        id = getLong("id"),
        name = getString("name"),
        emoji = getString("emoji"),
        visibility = FolderVisibility.valueOf(getString("visibility")),
        placeCount = getInt("place_count"),
        categories = (getArray("categories")?.array as Array<*>?)?.take(CATEGORY_PREVIEW)?.map { it as String }.orEmpty(),
    )

    private fun requireOwned(userId: Long, folderId: Long) {
        val owned = jdbc.sql("SELECT EXISTS (SELECT 1 FROM bookmark_folder WHERE id = :f AND user_id = :u)")
            .param("f", folderId)
            .param("u", userId)
            .query(Boolean::class.java)
            .single()
        if (!owned) throw BookmarkFolderNotFoundException(folderId)
    }

    private fun touch(folderId: Long) {
        jdbc.sql("UPDATE bookmark_folder SET updated_at = now() WHERE id = :f").param("f", folderId).update()
    }

    private fun <T> rejectingDuplicateName(write: () -> T): T =
        try {
            write()
        } catch (_: DuplicateKeyException) {
            throw DuplicateFolderNameException()
        }
}
