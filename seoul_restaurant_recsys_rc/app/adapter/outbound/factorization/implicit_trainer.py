import numpy as np
from implicit.cpu.als import AlternatingLeastSquares
from threadpoolctl import threadpool_limits

from app.application.port_out.factor_trainer import Factors
from app.domain.matrix import InteractionMatrix
from app.domain.params import AlsParams


class ImplicitFactorTrainer:
    """implicit.cpu ALS (cpu 클래스를 직접 써서 GPU 경로가 없다). 행렬 값은 신뢰도 c 그대로 쓰인다 (implicit 의 alpha 는 1.0 으로 둔다)."""

    def train(self, matrix: InteractionMatrix, params: AlsParams) -> Factors:
        model = AlternatingLeastSquares(
            factors=params.factors,
            regularization=params.regularization,
            iterations=params.iterations,
            random_state=params.seed,
            num_threads=1,
        )
        with threadpool_limits(limits=1, user_api="blas"):
            model.fit(matrix.matrix, show_progress=False)
        return Factors(
            user_factors=np.asarray(model.user_factors, dtype=np.float32),
            item_factors=np.asarray(model.item_factors, dtype=np.float32),
        )
