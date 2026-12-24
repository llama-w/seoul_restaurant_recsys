from typing import Protocol


class DeleteUserDataUseCase(Protocol):
    def delete(self, user_id: int) -> None:
        """탈퇴한 유저의 데이터를 모두 지운다. 여러 번 불러도 결과가 같다."""
        ...
