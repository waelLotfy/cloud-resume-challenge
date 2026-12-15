"""End-to-end browser tests for the visitor counter display.

Verifies AC-FR10-1 and AC-FR10-2: #visitor-count renders a numeric value
on load within 15 seconds, and increments by at least 1 after a reload.
"""

from __future__ import annotations

import re

from playwright.sync_api import Page, expect

from tests.e2e.conftest import get_site_url

NUMERIC_PATTERN = re.compile(r"^\d+$")
TIMEOUT_MS = 15_000


def test_visitor_counter_displays_and_increments_on_reload(page: Page) -> None:
    """#visitor-count shows a number within 15s, increments on reload, with no console/CSP errors."""
    site_url = get_site_url()
    counter = page.locator("#visitor-count")
    console_errors: list[str] = []
    page_errors: list[str] = []

    page.on(
        "console",
        lambda msg: console_errors.append(msg.text) if msg.type == "error" else None,
    )
    page.on("pageerror", lambda exc: page_errors.append(str(exc)))

    page.goto(f"{site_url}/")
    expect(counter).to_have_text(NUMERIC_PATTERN, timeout=TIMEOUT_MS)
    first_count = int(counter.inner_text().strip())

    with page.expect_response(
        lambda r: "/visitorCount/increment" in r.url and r.request.method == "POST",
        timeout=TIMEOUT_MS,
    ):
        page.reload()

    expect(counter).to_have_text(NUMERIC_PATTERN, timeout=TIMEOUT_MS)
    second_count = int(counter.inner_text().strip())

    assert second_count >= first_count + 1, (
        f"Expected count >= {first_count + 1} after reload, got {second_count}"
    )
    assert console_errors == [], f"Unexpected browser console errors: {console_errors}"
    assert page_errors == [], f"Unexpected browser page errors: {page_errors}"
