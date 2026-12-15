"""Unit tests for the GetVisitorCount Lambda handler.

Verifies AC-FR12-14-2 (offline, mocked DynamoDB, no AWS credentials).
"""

from __future__ import annotations

import importlib.util
import json
import logging
import sys
import types
from decimal import Decimal
from pathlib import Path
from unittest.mock import MagicMock

import pytest

HANDLER_PATH = (
    Path(__file__).resolve().parents[2]
    / "backend"
    / "functions"
    / "get_visitor_count"
    / "handler.py"
)


def _load_handler(monkeypatch: pytest.MonkeyPatch) -> tuple[types.ModuleType, MagicMock]:
    """Load get_visitor_count/handler.py with mocked boto3 and test env vars."""
    mock_table = MagicMock()
    mock_dynamodb = MagicMock()
    mock_dynamodb.Table.return_value = mock_table

    fake_boto3 = types.ModuleType("boto3")
    fake_boto3.resource = MagicMock(return_value=mock_dynamodb)

    monkeypatch.setenv("TABLE_NAME", "test-visitor-count")
    monkeypatch.setenv("AWS_DEFAULT_REGION", "eu-central-1")
    monkeypatch.setitem(sys.modules, "boto3", fake_boto3)

    spec = importlib.util.spec_from_file_location("get_visitor_count_handler", HANDLER_PATH)
    assert spec is not None and spec.loader is not None
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)

    fake_boto3.resource.assert_called_once_with("dynamodb")
    mock_dynamodb.Table.assert_called_once_with("test-visitor-count")
    return module, mock_table


def _assert_common_headers(headers: dict[str, str]) -> None:
    assert headers["Content-Type"] == "application/json"
    assert headers["Cache-Control"] == "no-store"
    lowered = {k.lower() for k in headers}
    assert "access-control-allow-origin" not in lowered


def test_get_visitor_count_returns_integer_from_decimal(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Verifies AC-FR12-14-2: existing Decimal item is returned as an int."""
    handler, mock_table = _load_handler(monkeypatch)
    mock_table.get_item.return_value = {
        "Item": {"id": "visitor_count", "count": Decimal(42)},
    }

    response = handler.lambda_handler({}, None)

    mock_table.get_item.assert_called_once_with(Key={"id": "visitor_count"})
    assert response["statusCode"] == 200
    _assert_common_headers(response["headers"])
    body = json.loads(response["body"])
    assert body == {"visitorCount": 42}
    assert type(body["visitorCount"]) is int


def test_get_visitor_count_missing_item_defaults_to_zero(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    """Verifies AC-FR12-14-2: missing DynamoDB item defaults visitorCount to 0."""
    handler, mock_table = _load_handler(monkeypatch)
    mock_table.get_item.return_value = {}

    response = handler.lambda_handler({}, None)

    mock_table.get_item.assert_called_once_with(Key={"id": "visitor_count"})
    assert response["statusCode"] == 200
    _assert_common_headers(response["headers"])
    body = json.loads(response["body"])
    assert body == {"visitorCount": 0}
    assert type(body["visitorCount"]) is int


def test_get_visitor_count_dynamodb_error_returns_500(
    monkeypatch: pytest.MonkeyPatch,
    caplog: pytest.LogCaptureFixture,
) -> None:
    """Verifies AC-FR12-14-2: DynamoDB error logs via logging and returns 500."""
    handler, mock_table = _load_handler(monkeypatch)
    mock_table.get_item.side_effect = RuntimeError("DynamoDB unavailable")

    with caplog.at_level(logging.ERROR):
        response = handler.lambda_handler({}, None)

    assert response["statusCode"] == 500
    _assert_common_headers(response["headers"])
    body = json.loads(response["body"])
    assert "error" in body
    assert isinstance(body["error"], str)
    assert "DynamoDB unavailable" not in body["error"]
    assert "Error getting visitor count" in caplog.text
