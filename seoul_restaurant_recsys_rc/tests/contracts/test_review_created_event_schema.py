import copy
import json
from pathlib import Path

import pytest
from jsonschema import Draft202012Validator, FormatChecker

SCHEMA_PATH = (
    Path(__file__).resolve().parents[3]
    / "contracts"
    / "events"
    / "place.review-created.json"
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


def test_spec_example_without_request_id_passes(validator, example):
    del example["requestId"]

    assert list(validator.iter_errors(example)) == []


def test_unknown_fields_are_allowed(validator, example):
    example["futureField"] = "ignored by consumers"

    assert list(validator.iter_errors(example)) == []


@pytest.mark.parametrize(
    ("field", "value"),
    [
        ("rating", 6),
        ("rating", 0),
        ("userId", 0),
        ("reviewId", 0),
        ("restaurantId", 0),
        ("userId", "42"),
    ],
)
def test_out_of_range_or_wrong_type_fails(validator, example, field, value):
    example[field] = value

    assert not validator.is_valid(example)


@pytest.mark.parametrize(
    "field",
    ["eventId", "occurredAt", "reviewId", "userId", "restaurantId", "rating"],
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
    assert "Redis 스트림 place.review-created" in schema["description"]
    assert "payload" in schema["description"]
