package com.example.seoul_restaurant_recsys_place.application.port.`in`

import com.example.seoul_restaurant_recsys_place.domain.BookmarkFolder
import com.example.seoul_restaurant_recsys_place.domain.BookmarkFolderChange
import com.example.seoul_restaurant_recsys_place.domain.NewBookmarkFolder
import com.example.seoul_restaurant_recsys_place.domain.PlaceSummary

class InvalidFolderIdException(message: String) : RuntimeException(message)

/**
 * 내 즐겨찾기 폴더 (spec/features/place-bookmark-folders.md).
 * 없거나 남의 폴더 id 는 [com.example.seoul_restaurant_recsys_place.application.port.out.BookmarkFolderNotFoundException].
 */
interface BookmarkFolderUseCase {
    /** 최근 수정 순. */
    fun list(userId: Long): List<BookmarkFolder>

    fun create(userId: Long, folder: NewBookmarkFolder): BookmarkFolder

    fun update(userId: Long, folderId: Long, change: BookmarkFolderChange): BookmarkFolder

    fun delete(userId: Long, folderId: Long)

    /** 넣은 순 최근부터. 문 닫은 가게는 뺀다. */
    fun places(userId: Long, folderId: Long): List<PlaceSummary>

    fun addPlace(userId: Long, folderId: Long, restaurantId: Long)

    fun removePlace(userId: Long, folderId: Long, restaurantId: Long)

    fun folderIdsContaining(userId: Long, restaurantId: Long): List<Long>
}
