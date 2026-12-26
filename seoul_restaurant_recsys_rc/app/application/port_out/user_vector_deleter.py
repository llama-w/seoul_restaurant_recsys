from collections.abc import Collection
from typing import Protocol


class UserVectorDeleter(Protocol):
    def list_versions(self) -> set[int]: ...

    def delete_users(self, run_id: int, user_ids: Collection[int]) -> None:
        """run 의 users hash 에서 그 유저들의 벡터를 지운다. 없는 유저는 무시한다."""
        ...
