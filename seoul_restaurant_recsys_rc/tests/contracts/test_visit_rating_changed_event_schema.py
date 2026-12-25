import copy
import json
from pathlib import Path

import pytest
from jsonschema import Draft202012Validator, FormatChecker

SCHEMA_PATH = (
    Path(__file__).resolve().parents[3]
    / "contracts"
    / "events"
    / "place.visit-rating-changed.json"
)


@pytest.fixture(scope="module")
def schema() -> dict:
    return json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))


@pytest.fixture(scope="module")
def validator(schema) -> Draft202012Validator:
    return Draft202012Validator(schema, format_checker=FormatChecker())


@pytest.fixture
def example(schema) -> dict:
    return copy.deepcopy(schema["examples"][0])


def test_schema_is_valid_draft_2020_12(schema):
    assert schema["$schema"] == "https://json-schema.org/draft/2020-12/schema"
    Draft202012Validator.check_schema(schema)


def test_example_passes(validator, example):
    assert list(validator.iter_errors(example)) == []


def test_null_rating_example_without_request_id_passes(validator, schema):
    deleted = schema["examples"][1]

    assert deleted["rating"] is None
    assert "requestId" not in deleted
    assert list(validator.iter_errors(deleted)) == []


def test_unknown_fields_are_allowed(validator, example):
    example["futureField"] = "ignored by consumers"

    assert list(validator.iter_errors(example)) == []


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("rating", 6),
        ("rating", 0),
        ("userId", 0),
        ("restaurantId", 0),
        ("userId", "42"),
    ],
)
def test_out_of_range_or_wrong_type_fails(validator, example, field, value):
    example[field] = value

    assert not validator.is_valid(example)


@pytest.mark.parametrize(
    "field",
    ["eventId", "occurredAt", "userId", "restaurantId", "rating"],
)
def test_missing_required_field_fails(validator, example, field):
    del example[field]

    assert not validator.is_valid(example)


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("occurredAt", "not-a-date"),
        ("occurredAt", "2026-11-16"),
        ("eventId", "not-a-uuid"),
    ],
)
def test_bad_formats_fail(validator, example, field, value):
    example[field] = value

    assert not validator.is_valid(example)


def test_description_names_redis_stream_not_kafka(schema):
    assert "Kafka" not in schema["description"]
    assert "Redis 스트림 place.visit-rating-changed" in schema["description"]
    assert "payload" in schema["description"]
