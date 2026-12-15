"""End-to-end HTTP-to-HTTPS redirect tests.

Verifies AC-FR5-1: HTTP requests to apex and www receive a 301 redirect
to the corresponding HTTPS address without following redirects.
"""

from __future__ import annotations

from tests.e2e.conftest import get_site_hosts


def test_http_redirects_to_https_with_301(e2e_request_context) -> None:
    """Plain HTTP requests return 301 pointing to the HTTPS address."""
    apex_host, www_host = get_site_hosts()

    for host in (apex_host, www_host):
        response = e2e_request_context.get(f"http://{host}/", max_redirects=0)
        assert response.status == 301, f"Expected 301 for http://{host}/, got {response.status}"
        location = response.headers.get("location", "")
        assert location.startswith(f"https://{host}"), (
            f"Expected redirect to https://{host}, got {location!r}"
        )
