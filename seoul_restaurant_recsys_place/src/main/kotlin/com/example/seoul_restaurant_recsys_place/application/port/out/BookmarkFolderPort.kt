package com.example.seoul_restaurant_recsys_place.application.port.out

import com.example.seoul_restaurant_recsys_place.domain.BookmarkFolder
import com.example.seoul_restaurant_recsys_place.domain.BookmarkFolderChange
import com.example.seoul_restaurant_recsys_place.domain.NewBookmarkFolder
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary

class BookmarkFolderNotFoundException(val folderId: Long) : RuntimeException("folder $folderId not found")

class DuplicateFolderNameException : RuntimeException("같은 이름의 폴더가 있습니다.")

/**
 * 쓰기는 한 트랜잭션이고 같은 유저끼리 직렬화한다 (상한, 저장과의 일관성).
 * 없거나 남의 폴더면 [BookmarkFolderNotFoundException].
 */
interface BookmarkFolderPort {
    fun findAll(userId: Long): List<BookmarkFolder>

    /** 이름이 겹치면 [DuplicateFolderNameException], 상한이면 FolderLimitException. */
    fun create(userId: Long, folder: NewBookmarkFolder): BookmarkFolder

    /** 이름이 겹치면 [DuplicateFolderNameException]. */
    fun update(userId: Long, folderId: Long, change: BookmarkFolderChange): BookmarkFolder

    /** 저장(하트)은 남긴다. */
    fun delete(userId: Long, folderId: Long)

    /** 영업 중인 가게만 넣은 순 최근부터. */
    fun findActivePlaces(userId: Long, folderId: Long): List<PlaceSummary>

    /**
     * 저장(하트)이 없으면 같이 저장한다. 이미 넣었으면 그대로 둔다.
     * 음식점이 없거나 폐업이면 [RestaurantNotFoundException], 상한이면 BookmarkLimitException 또는 FolderPlaceLimitException.
     */
    fun addPlace(userId: Long, folderId: Long, restaurantId: Long)

    /** 없어도 성공. 저장(하트)은 남긴다. */
    fun removePlace(userId: Long, folderId: Long, restaurantId: Long)

    fun findFolderIds(userId: Long, restaurantId: Long): List<Long>
}
