package com.example.seoul_restaurant_recsys_place.application.service

import com.example.seoul_restaurant_recsys_place.application.port.`in`.BookmarkFolderUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.BookmarkFolderPort
import com.example.seoul_restaurant_recsys_place.domain.BookmarkFolderChange
import com.example.seoul_restaurant_recsys_place.domain.NewBookmarkFolder

/** 상한 확인과 저장은 port 메서드 하나가 한 트랜잭션으로 끝낸다 (규칙은 domain 의 BookmarkFolders). */
class BookmarkFolderService(
    private val folderPort: BookmarkFolderPort,
) : BookmarkFolderUseCase {

    override fun list(userId: Long) = folderPort.findAll(userId)

    override fun create(userId: Long, folder: NewBookmarkFolder) = folderPort.create(userId, folder)

    override fun update(userId: Long, folderId: Long, change: BookmarkFolderChange) =
        folderPort.update(userId, folderId, change)

    override fun delete(userId: Long, folderId: Long) = folderPort.delete(userId, folderId)

    override fun places(userId: Long, folderId: Long) = folderPort.findActivePlaces(userId, folderId)

    override fun addPlace(userId: Long, folderId: Long, restaurantId: Long) =
        folderPort.addPlace(userId, folderId, restaurantId)

    override fun removePlace(userId: Long, folderId: Long, restaurantId: Long) =
        folderPort.removePlace(userId, folderId, restaurantId)

    override fun folderIdsContaining(userId: Long, restaurantId: Long) = folderPort.findFolderIds(userId, restaurantId)
}
