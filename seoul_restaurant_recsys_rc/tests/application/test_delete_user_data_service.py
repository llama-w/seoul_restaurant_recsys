from app.application.service.delete_user_data import DeleteUserDataService


def test_marks_user_deleted_before_removing_vectors_from_every_run():
    calls = []

    class Deletions:
        def delete_user(self, user_id):
            calls.append(("rows", user_id))

    class Vectors:
        def list_versions(self):
            return {3, 7}

        def delete_users(self, run_id, user_ids):
            calls.append((run_id, user_ids))

    DeleteUserDataService(Deletions(), Vectors()).delete(42)

    # 순서가 중요하다: 표시가 먼저여야 그 뒤에 끝나는 학습이 표시를 보고 벡터를 지운다
    assert calls[0] == ("rows", 42)
    assert sorted(calls[1:]) == [(3, [42]), (7, [42])]
