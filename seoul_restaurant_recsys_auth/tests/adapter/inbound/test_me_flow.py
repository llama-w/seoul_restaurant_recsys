"""GET/PATCH /api/v1/auth/me (spec/features/user-onboarding.md). 유저는 gateway 가 넣는 X-User-Id 로만 정한다."""

import pytest

from tests.adapter.inbound.test_auth_flow import client, signup  # noqa: F401 - 픽스처

ME = "/api/v1/auth/me"


async def me(client, user_id: str | None):  # noqa: F811
    headers = {} if user_id is None else {"X-User-Id": user_id}
    return await client.get(ME, headers=headers)


async def patch_me(client, user_id: str | None, body):  # noqa: F811
    headers = {} if user_id is None else {"X-User-Id": user_id}
    return await client.patch(ME, headers=headers, json=body)


def error_code(response) -> str:
    return response.json()["result"]["errorCode"]


@pytest.fixture
async def two_users(client):  # noqa: F811
    await signup(client, "me@example.com")  # id 1
    await signup(client, "other@example.com")  # id 2
    return client


async def test_get_me_returns_own_generated_nickname(two_users):
    response = await me(two_users, "1")

    assert response.status_code == 200
    body = response.json()
    assert body["code"] == 200
    assert body["result"]["id"] == 1
    assert 2 <= len(body["result"]["nickname"]) <= 12
    assert (
        body["result"]["nickname"]
        != (await me(two_users, "2")).json()["result"]["nickname"]
    )


@pytest.mark.parametrize("user_id", [None, "", "abc", "0", "-1", "1 2", "01", "1.0"])
async def test_missing_or_malformed_user_id_is_401(two_users, user_id):
    get = await me(two_users, user_id)
    patch = await patch_me(two_users, user_id, {"nickname": "새 닉네임"})

    for response in (get, patch):
        assert response.status_code == 401
        assert error_code(response) == "AUTH_AUTH_REQUIRED"
    assert (await me(two_users, "1")).json()["result"]["nickname"] != "새 닉네임"


async def test_unknown_user_is_401(two_users):
    assert error_code(await me(two_users, "999")) == "AUTH_AUTH_REQUIRED"
    response = await patch_me(two_users, "999", {"nickname": "새 닉네임"})
    assert (response.status_code, error_code(response)) == (401, "AUTH_AUTH_REQUIRED")


async def test_patch_me_changes_only_own_nickname(two_users):
    other_before = (await me(two_users, "2")).json()["result"]["nickname"]

    response = await patch_me(two_users, "1", {"nickname": "  새 닉네임 "})

    assert response.status_code == 200
    assert response.json() == {
        "code": 200,
        "result": {"id": 1, "nickname": "새 닉네임"},
    }
    assert (await me(two_users, "1")).json()["result"]["nickname"] == "새 닉네임"
    assert (await me(two_users, "2")).json()["result"]["nickname"] == other_before


@pytest.mark.parametrize("nickname", ["가", "가" * 13, "고양이!", "고양이😀", "a  b"])
async def test_invalid_nickname_is_400(two_users, nickname):
    response = await patch_me(two_users, "1", {"nickname": nickname})

    assert (response.status_code, error_code(response)) == (
        400,
        "AUTH_INVALID_NICKNAME",
    )


@pytest.mark.parametrize("body", [{}, {"nickname": None}, {"nickname": 3}, []])
async def test_malformed_body_is_400_invalid_request(two_users, body):
    response = await patch_me(two_users, "1", body)

    assert (response.status_code, error_code(response)) == (
        400,
        "AUTH_INVALID_REQUEST",
    )


async def test_nickname_taken_ignoring_case_is_409(two_users):
    await patch_me(two_users, "2", {"nickname": "Tasty Cat"})

    response = await patch_me(two_users, "1", {"nickname": "tasty cat"})

    assert (response.status_code, error_code(response)) == (
        409,
        "AUTH_NICKNAME_TAKEN",
    )
    assert (await me(two_users, "1")).json()["result"]["nickname"] != "tasty cat"
