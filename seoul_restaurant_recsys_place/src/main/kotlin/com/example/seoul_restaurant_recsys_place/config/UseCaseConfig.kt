package com.example.seoul_restaurant_recsys_place.config

import com.example.seoul_restaurant_recsys_place.application.port.`in`.BookmarkFolderUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.BookmarkUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.CreateReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.DeleteUserDataUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.FoodPreferenceUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.GetPlaceUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.GetTileUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.MyReviewsUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicListUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.RecommendPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.ReviewTagUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchLocationsUseCase
import com.example.seoul_restaurant_recsys_place.application.port.`in`.SearchPlacesUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.BookmarkFolderPort
import com.example.seoul_restaurant_recsys_place.application.port.out.BookmarkPort
import com.example.seoul_restaurant_recsys_place.application.port.out.FoodPreferencePort
import com.example.seoul_restaurant_recsys_place.application.port.out.LocationSearchPort
import com.example.seoul_restaurant_recsys_place.application.port.out.MyReviewPort
import com.example.seoul_restaurant_recsys_place.application.port.out.NicknamePort
import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceDetailPort
import com.example.seoul_restaurant_recsys_place.application.port.out.PlaceQueryPort
import com.example.seoul_restaurant_recsys_place.application.port.out.PublicListPort
import com.example.seoul_restaurant_recsys_place.application.port.out.RankingPort
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewEventPublisher
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewTagQueryPort
import com.example.seoul_restaurant_recsys_place.application.port.out.ReviewWritePort
import com.example.seoul_restaurant_recsys_place.application.port.out.TileCachePort
import com.example.seoul_restaurant_recsys_place.application.port.out.UserDataPort
import com.example.seoul_restaurant_recsys_place.application.service.BookmarkFolderService
import com.example.seoul_restaurant_recsys_place.application.service.BookmarkService
import com.example.seoul_restaurant_recsys_place.application.port.`in`.EditReviewUseCase
import com.example.seoul_restaurant_recsys_place.application.service.CreateReviewService
import com.example.seoul_restaurant_recsys_place.application.service.EditReviewService
import com.example.seoul_restaurant_recsys_place.application.service.PublicReviewService
import com.example.seoul_restaurant_recsys_place.application.port.`in`.PublicReviewsUseCase
import com.example.seoul_restaurant_recsys_place.application.port.out.PublicReviewPort
import com.example.seoul_restaurant_recsys_place.application.service.ReviewWriteFollowUp
import com.example.seoul_restaurant_recsys_place.domain.VisitDates
import java.time.Clock
import com.example.seoul_restaurant_recsys_place.application.service.DeleteUserDataService
import com.example.seoul_restaurant_recsys_place.application.service.FoodPreferenceService
import com.example.seoul_restaurant_recsys_place.application.service.GetPlaceService
import com.example.seoul_restaurant_recsys_place.application.service.GetTileService
import com.example.seoul_restaurant_recsys_place.application.service.MyReviewService
import com.example.seoul_restaurant_recsys_place.application.service.PublicListService
import com.example.seoul_restaurant_recsys_place.application.service.RecommendPlacesService
import com.example.seoul_restaurant_recsys_place.application.service.ReviewTagService
import com.example.seoul_restaurant_recsys_place.application.service.SearchLocationsService
import com.example.seoul_restaurant_recsys_place.application.service.SearchPlacesService
import org.springframework.boot.context.properties.EnableConfigurationProperties
import org.springframework.context.annotation.Bean
import org.springframework.context.annotation.Configuration

/** application 계층은 프레임워크를 모르므로 빈 조립은 config에서 한다. */
@Configuration
@EnableConfigurationProperties(RecommendClientProperties::class, AuthClientProperties::class)
class UseCaseConfig {

    @Bean
    fun searchPlacesUseCase(placeQueryPort: PlaceQueryPort): SearchPlacesUseCase =
        SearchPlacesService(placeQueryPort)

    @Bean
    fun getPlaceUseCase(placeDetailPort: PlaceDetailPort): GetPlaceUseCase = GetPlaceService(placeDetailPort)

    @Bean
    fun searchLocationsUseCase(locationSearchPort: LocationSearchPort): SearchLocationsUseCase =
        SearchLocationsService(locationSearchPort)

    @Bean
    fun recommendPlacesUseCase(
        placeQueryPort: PlaceQueryPort,
        rankingPort: RankingPort,
        properties: RecommendClientProperties,
        foodPreferencePort: FoodPreferencePort,
    ): RecommendPlacesUseCase =
        RecommendPlacesService(placeQueryPort, rankingPort, properties.candidateLimit, foodPreferencePort, properties.engine)

    @Bean
    fun foodPreferenceUseCase(foodPreferencePort: FoodPreferencePort): FoodPreferenceUseCase =
        FoodPreferenceService(foodPreferencePort)

    @Bean
    fun bookmarkUseCase(bookmarkPort: BookmarkPort): BookmarkUseCase = BookmarkService(bookmarkPort)

    @Bean
    fun bookmarkFolderUseCase(bookmarkFolderPort: BookmarkFolderPort): BookmarkFolderUseCase =
        BookmarkFolderService(bookmarkFolderPort)

    @Bean
    fun publicListUseCase(
        publicListPort: PublicListPort,
        nicknamePort: NicknamePort,
        myReviewPort: MyReviewPort,
    ): PublicListUseCase = PublicListService(publicListPort, nicknamePort, myReviewPort)

    @Bean
    fun clock(): Clock = Clock.system(VisitDates.ZONE)

    @Bean
    fun reviewWriteFollowUp(reviewEventPublisher: ReviewEventPublisher, tileCachePort: TileCachePort, clock: Clock) =
        ReviewWriteFollowUp(reviewEventPublisher, tileCachePort, clock)

    @Bean
    fun createReviewUseCase(reviewWritePort: ReviewWritePort, followUp: ReviewWriteFollowUp): CreateReviewUseCase =
        CreateReviewService(reviewWritePort, followUp)

    @Bean
    fun publicReviewsUseCase(publicReviewPort: PublicReviewPort, nicknamePort: NicknamePort): PublicReviewsUseCase =
        PublicReviewService(publicReviewPort, nicknamePort)

    @Bean
    fun editReviewUseCase(reviewWritePort: ReviewWritePort, followUp: ReviewWriteFollowUp): EditReviewUseCase =
        EditReviewService(reviewWritePort, followUp)

    @Bean
    fun deleteUserDataUseCase(userDataPort: UserDataPort, tileCachePort: TileCachePort): DeleteUserDataUseCase =
        DeleteUserDataService(userDataPort, tileCachePort)

    @Bean
    fun reviewTagUseCase(reviewTagQueryPort: ReviewTagQueryPort): ReviewTagUseCase = ReviewTagService(reviewTagQueryPort)

    @Bean
    fun myReviewsUseCase(myReviewPort: MyReviewPort): MyReviewsUseCase = MyReviewService(myReviewPort)

    @Bean
    fun getTileUseCase(placeQueryPort: PlaceQueryPort, tileCachePort: TileCachePort): GetTileUseCase =
        GetTileService(placeQueryPort, tileCachePort)
}
