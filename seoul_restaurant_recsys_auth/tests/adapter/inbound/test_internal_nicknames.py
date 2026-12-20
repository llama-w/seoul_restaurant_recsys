"""POST /internal/v1/users/nicknames (contracts/openapi/auth-internal.yml)."""

import pytest

from tests.adapter.inbound.test_auth_flow import client, signup  # noqa: F401 - 픽스처

URL = "/internal/v1/users/nicknames"


async def test_returns_id_and_nickname_only(client):  # noqa: F811
    await signup(client, "me@example.com")  # id 1
    await signup(client, "other@example.com")  # id 2
    mine = (await client.get("/api/v1/auth/me", headers={"X-User-Id": "1"})).json()

    response = await client.post(URL, json={"userIds": [1, 999]})

    assert response.status_code == 200
    assert response.json() == {
        "code": 200,
        "result": {"items": [{"id": 1, "nickname": mine["result"]["nickname"]}]},
    }
    assert "@" not in response.text


async def test_empty_ids_give_empty_items(client):  # noqa: F811
    response = await client.post(URL, json={"userIds": []})

    assert response.json() == {"code": 200, "result": {"items": []}}


async def test_fifty_ids_are_allowed(client):  # noqa: F811
    response = await client.post(URL, json={"userIds": list(range(1, 51))})

    assert response.status_code == 200


@pytest.mark.parametrize(
    "body",
    [
        {"userIds": list(range(1, 52))},
        {"userIds": [0]},
        {"userIds": [2**63]},
        {"userIds": ["1"]},
        {"userIds": [True]},
        {},
    ],
)
async def test_invalid_body_is_400(client, body):  # noqa: F811
    response = await client.post(URL, json=body)

    assert response.status_code == 400
    assert response.json()["result"]["errorCode"] == "AUTH_INVALID_REQUEST"
