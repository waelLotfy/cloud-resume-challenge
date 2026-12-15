"""End-to-end site availability tests.

Verifies AC-FR4-1: apex and www return HTTP 200 over HTTPS with resume content,
and the direct S3 bucket URL is not publicly readable (HTTP 403).
"""

from __future__ import annotations

from tests.e2e.conftest import get_s3_bucket_url, get_site_hosts


def test_apex_and_www_return_resume_over_https(e2e_request_context) -> None:
    """Both apex and www HTTPS endpoints return 200 with the resume HTML."""
    apex_host, www_host = get_site_hosts()

    for host in (apex_host, www_host):
        response = e2e_request_context.get(f"https://{host}/")
        assert response.status == 200, f"Expected 200 for https://{host}/, got {response.status}"
        body = response.text()
        assert "<title>" in body
        assert 'id="visitor-count"' in body


def test_direct_s3_bucket_url_is_forbidden(e2e_request_context) -> None:
    """Direct access to the private S3 origin returns HTTP 403."""
    s3_url = get_s3_bucket_url()
    response = e2e_request_context.get(s3_url, max_redirects=0)
    assert response.status == 403, f"Expected 403 for direct S3 URL, got {response.status}"
