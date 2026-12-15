"""Shared configuration and fixtures for end-to-end site tests."""

from __future__ import annotations

import os
from urllib.parse import urlparse

import pytest

DEFAULT_SITE_URL = "https://wael-amr.com"
DEFAULT_S3_BUCKET_URL = (
    "https://wael-cloud-resume-2026.s3.eu-central-1.amazonaws.com/index.html"
)


def get_site_url() -> str:
    """Return the configured base HTTPS URL for the live site."""
    return os.environ.get("SITE_URL", DEFAULT_SITE_URL).rstrip("/")


def get_site_hosts() -> tuple[str, str]:
    """Return (apex_host, www_host) derived from SITE_URL."""
    parsed = urlparse(get_site_url())
    host = parsed.netloc
    apex_host = host.removeprefix("www.")
    return apex_host, f"www.{apex_host}"


def get_s3_bucket_url() -> str:
    """Return the direct S3 object URL that must not be publicly readable."""
    return os.environ.get("S3_BUCKET_URL", DEFAULT_S3_BUCKET_URL)


@pytest.fixture(scope="session")
def e2e_request_context(playwright):
    """Playwright API request context for HTTP-level E2E checks."""
    request_context = playwright.request.new_context()
    yield request_context
    request_context.dispose()
