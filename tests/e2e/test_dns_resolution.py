"""End-to-end DNS resolution tests.

Verifies AC-FR7-1: both apex and www hostnames resolve via standard library DNS.
"""

from __future__ import annotations

import socket

from tests.e2e.conftest import get_site_hosts


def test_apex_and_www_resolve_via_dns() -> None:
    """Both apex and www resolve to at least one address record."""
    apex_host, www_host = get_site_hosts()

    for host in (apex_host, www_host):
        records = socket.getaddrinfo(host, 443, type=socket.SOCK_STREAM)
        assert len(records) > 0, f"Expected DNS records for {host}"
