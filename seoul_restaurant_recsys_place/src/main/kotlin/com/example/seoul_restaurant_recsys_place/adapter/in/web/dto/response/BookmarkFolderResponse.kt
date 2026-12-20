package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response

import com.example.seoul_restaurant_recsys_place.domain.BookmarkFolder

data class BookmarkFolderResponse(
    val id: Long,
    val name: String,
    val emoji: String,
    val visibility: String,
    val placeCount: Int,
    val categories: List<String>,
) {
    companion object {
        fun from(folder: BookmarkFolder) = BookmarkFolderResponse(
            id = folder.id,
            name = folder.name,
            emoji = folder.emoji,
            visibility = folder.visibility.name,
            placeCount = folder.placeCount,
            categories = folder.categories,
        )
    }
}

data class BookmarkFolderListResponse(val items: List<BookmarkFolderResponse>)

data class BookmarkFolderDeletedResponse(val folderId: Long, val deleted: Boolean)

data class BookmarkFolderItemResponse(val folderId: Long, val restaurantId: Long, val inFolder: Boolean)

data class BookmarkFolderIdsResponse(val folderIds: List<Long>)
