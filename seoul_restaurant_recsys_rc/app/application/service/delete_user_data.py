from app.application.port_out.deleted_users import UserDataDeleter
from app.application.port_out.user_vector_deleter import UserVectorDeleter


class DeleteUserDataService:
    """탈퇴한 유저의 interaction 과 모든 run 의 벡터를 지운다 (spec/features/auth-account-deletion.md).

    탈퇴 표시를 커밋한 뒤 벡터를 지운다. 학습은 벡터를 다 쓴 뒤 표시를 읽으므로 어느 쪽이 먼저 끝나도 벡터가 남지 않는다.
    """

    def __init__(self, users: UserDataDeleter, vectors: UserVectorDeleter):
        self._users = users
        self._vectors = vectors

    def delete(self, user_id: int) -> None:
        self._users.delete_user(user_id)
        for run_id in self._vectors.list_versions():
            self._vectors.delete_users(run_id, [user_id])
