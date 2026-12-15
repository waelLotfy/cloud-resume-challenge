"""End-to-end CloudFront routing header tests.

Verifies AC-FR8-1: HTTPS responses for apex and www include CloudFront headers.
"""

from __future__ import annotations

from tests.e2e.conftest import get_site_hosts


def test_responses_carry_cloudfront_headers(e2e_request_context) -> None:
    """Both apex and www responses include x-amz-cf-id and CloudFront via headers."""
    apex_host, www_host = get_site_hosts()

    for host in (apex_host, www_host):
        response = e2e_request_context.get(f"https://{host}/")
        assert response.status == 200, f"Expected 200 for https://{host}/, got {response.status}"
        assert response.headers.get("x-amz-cf-id"), (
            f"Missing x-amz-cf-id header on https://{host}/"
        )
        via_header = response.headers.get("via", "")
        assert "cloudfront" in via_header.lower(), (
            f"Expected CloudFront in via header on https://{host}/, got {via_header!r}"
        )
