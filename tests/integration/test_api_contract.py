"""Contract tests for the live visitor counter HTTP API.

Verifies routing, error handling, CORS headers, and Cache-Control headers
against the deployed API Gateway endpoint using Playwright's API request context.
"""

from __future__ import annotations

import os

DEFAULT_API_BASE_URL = "https://gbxfq66ns3.execute-api.eu-central-1.amazonaws.com"
API_BASE_URL = os.environ.get("API_BASE_URL", DEFAULT_API_BASE_URL).rstrip("/")


def test_unknown_and_wrong_method_routes_return_404_without_changing_count(
    api_request_context,
) -> None:
    """Unknown paths and GET on the increment path return 404 and do not mutate count."""
    before_response = api_request_context.get(f"{API_BASE_URL}/visitorCount")
    assert before_response.ok, f"Expected 2xx, got {before_response.status}"
    count_before = before_response.json()["visitorCount"]

    unknown_response = api_request_context.get(f"{API_BASE_URL}/nonexistent-route")
    assert unknown_response.status == 404, (
        f"Expected 404 for unknown path, got {unknown_response.status}"
    )

    wrong_method_response = api_request_context.get(
        f"{API_BASE_URL}/visitorCount/increment"
    )
    assert wrong_method_response.status == 404, (
        f"Expected 404 for GET /visitorCount/increment, got {wrong_method_response.status}"
    )

    after_response = api_request_context.get(f"{API_BASE_URL}/visitorCount")
    assert after_response.ok, f"Expected 2xx, got {after_response.status}"
    count_after = after_response.json()["visitorCount"]

    assert count_after == count_before


def test_cors_allows_configured_origin_and_omits_disallowed_origin(
    api_request_context,
) -> None:
    """CORS header is returned for https://wael-amr.com and omitted for untrusted origins."""
    allowed_response = api_request_context.get(
        f"{API_BASE_URL}/visitorCount",
        headers={"Origin": "https://wael-amr.com"},
    )
    assert allowed_response.ok, f"Expected 2xx, got {allowed_response.status}"
    assert (
        allowed_response.headers.get("access-control-allow-origin")
        == "https://wael-amr.com"
    )

    disallowed_response = api_request_context.get(
        f"{API_BASE_URL}/visitorCount",
        headers={"Origin": "https://evil.example"},
    )
    assert disallowed_response.ok, f"Expected 2xx, got {disallowed_response.status}"
    assert "access-control-allow-origin" not in disallowed_response.headers


def test_both_routes_return_cache_control_no_store(api_request_context) -> None:
    """Both GET /visitorCount and POST /visitorCount/increment return Cache-Control: no-store."""
    get_response = api_request_context.get(f"{API_BASE_URL}/visitorCount")
    assert get_response.ok, f"Expected 2xx, got {get_response.status}"
    assert get_response.headers.get("cache-control") == "no-store"

    post_response = api_request_context.post(f"{API_BASE_URL}/visitorCount/increment")
    assert post_response.ok, f"Expected 2xx, got {post_response.status}"
    assert post_response.headers.get("cache-control") == "no-store"
