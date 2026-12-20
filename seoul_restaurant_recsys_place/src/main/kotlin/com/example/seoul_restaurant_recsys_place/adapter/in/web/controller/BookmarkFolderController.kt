package com.example.seoul_restaurant_recsys_place.adapter.`in`.web.controller

import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.ApiResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseFolderChange
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseFolderId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseNewFolder
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseRestaurantId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.common.parseUserId
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.BookmarkFolderDeletedResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.BookmarkFolderIdsResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.BookmarkFolderItemResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.BookmarkFolderListResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.BookmarkFolderResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PlaceListResponse
import com.example.seoul_restaurant_recsys_place.adapter.`in`.web.dto.response.PlaceResponse
import com.example.seoul_restaurant_recsys_place.application.port.`in`.BookmarkFolderUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MissingUserIdException
import org.springframework.http.HttpStatus
import org.springframework.http.ResponseEntity
import org.springframework.web.bind.annotation.DeleteMapping
import org.springframework.web.bind.annotation.GetMapping
import org.springframework.web.bind.annotation.PatchMapping
import org.springframework.web.bind.annotation.PathVariable
import org.springframework.web.bind.annotation.PostMapping
import org.springframework.web.bind.annotation.PutMapping
import org.springframework.web.bind.annotation.RequestBody
import org.springframework.web.bind.annotation.RequestHeader
import org.springframework.web.bind.annotation.RequestMapping
import org.springframework.web.bind.annotation.RestController
import tools.jackson.databind.json.JsonMapper

/** 즐겨찾기 폴더 (contracts/openapi/place-bookmark-folders.yml). 검증 순서: X-User-Id → 경로 id → 본문 (첫 오류로 응답). */
@RestController
@RequestMapping("/api/v1/places")
class BookmarkFolderController(
    private val folders: BookmarkFolderUseCase,
    private val jsonMapper: JsonMapper,
) {

    @GetMapping("/bookmark-folders")
    fun list(
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<BookmarkFolderListResponse> = ApiResponse.ok(
        BookmarkFolderListResponse(folders.list(requireUserId(userId)).map(BookmarkFolderResponse::from))
    )

    @PostMapping("/bookmark-folders")
    fun create(
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
        @RequestBody(required = false) body: String?,
    ): ResponseEntity<ApiResponse<BookmarkFolderResponse>> {
        val user = requireUserId(userId)
        val folder = folders.create(user, parseNewFolder(jsonMapper, body))
        return ResponseEntity.status(HttpStatus.CREATED)
            .body(ApiResponse(HttpStatus.CREATED.value(), BookmarkFolderResponse.from(folder)))
    }

    @PatchMapping("/bookmark-folders/{folderId}")
    fun update(
        @PathVariable folderId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
        @RequestBody(required = false) body: String?,
    ): ApiResponse<BookmarkFolderResponse> {
        val user = requireUserId(userId)
        val id = parseFolderId(folderId)
        return ApiResponse.ok(BookmarkFolderResponse.from(folders.update(user, id, parseFolderChange(jsonMapper, body))))
    }

    @DeleteMapping("/bookmark-folders/{folderId}")
    fun delete(
        @PathVariable folderId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<BookmarkFolderDeletedResponse> {
        val user = requireUserId(userId)
        val id = parseFolderId(folderId)
        folders.delete(user, id)
        return ApiResponse.ok(BookmarkFolderDeletedResponse(id, deleted = true))
    }

    @GetMapping("/bookmark-folders/{folderId}/places")
    fun places(
        @PathVariable folderId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<PlaceListResponse> {
        val user = requireUserId(userId)
        val places = folders.places(user, parseFolderId(folderId))
        return ApiResponse.ok(PlaceListResponse(places.map(PlaceResponse::from)))
    }

    @PutMapping("/bookmark-folders/{folderId}/places/{placeId}")
    fun addPlace(
        @PathVariable folderId: String,
        @PathVariable placeId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<BookmarkFolderItemResponse> {
        val user = requireUserId(userId)
        val folder = parseFolderId(folderId)
        val restaurantId = parseRestaurantId(placeId)
        folders.addPlace(user, folder, restaurantId)
        return ApiResponse.ok(BookmarkFolderItemResponse(folder, restaurantId, inFolder = true))
    }

    @DeleteMapping("/bookmark-folders/{folderId}/places/{placeId}")
    fun removePlace(
        @PathVariable folderId: String,
        @PathVariable placeId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<BookmarkFolderItemResponse> {
        val user = requireUserId(userId)
        val folder = parseFolderId(folderId)
        val restaurantId = parseRestaurantId(placeId)
        folders.removePlace(user, folder, restaurantId)
        return ApiResponse.ok(BookmarkFolderItemResponse(folder, restaurantId, inFolder = false))
    }

    @GetMapping("/{placeId}/bookmark-folders")
    fun folderIdsOfPlace(
        @PathVariable placeId: String,
        @RequestHeader(name = "X-User-Id", required = false) userId: String?,
    ): ApiResponse<BookmarkFolderIdsResponse> {
        val user = requireUserId(userId)
        return ApiResponse.ok(BookmarkFolderIdsResponse(folders.folderIdsContaining(user, parseRestaurantId(placeId))))
    }

    private fun requireUserId(raw: String?): Long = parseUserId(raw ?: throw MissingUserIdException())
}
