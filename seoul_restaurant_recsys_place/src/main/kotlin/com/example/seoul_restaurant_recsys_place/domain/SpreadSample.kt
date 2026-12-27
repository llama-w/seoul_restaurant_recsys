package com.example.seoul_restaurant_recsys_place.domain

/**
 * 넓은 화면의 칸 퍼뜨리기 후보를 얼마나 줄여 계산할지 (spec/features/place-recommend-sample.md).
 * [maxBucket] 보다 작은 sample_bucket 만 계산한다. 칸 안 순서도 scatterKey 오름차순이라, 칸마다 먼저 뽑히는 가게는 표본에 남는다.
 */
enum class SpreadSample(val maxBucket: Int) {
    ALL(64),
    SIXTEENTH(4),
    SIXTY_FOURTH(1),
    ;

    companion object {
        /** 이 수보다 적게 남는 첫 단계를 고른다. 운영에서 16,000곳 계산이 약 0.3초다 */
        const val CAP = 16_000

        /** [countUpTo] 는 그 단계의 범위 안 가게 수를 [CAP] 까지 센다. 상한 아래 단계를 찾으면 뒤 단계는 세지 않는다. */
        fun choose(countUpTo: (SpreadSample) -> Int): SpreadSample =
            entries.firstOrNull { countUpTo(it) < CAP } ?: SIXTY_FOURTH
    }
}
