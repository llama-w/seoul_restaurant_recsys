from typing import Protocol


class UserDataDeleter(Protocol):
    def delete_user(self, user_id: int) -> None:
        """탈퇴로 표시하고 interaction 을 지운다 (한 트랜잭션, 멱등)."""
        ...


class DeletedUserReader(Protocol):
    def is_deleted(self, user_id: int) -> bool: ...

    def read_all_deleted(self) -> set[int]: ...
