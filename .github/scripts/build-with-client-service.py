"""Run a native build with normalized client service environment values."""

import base64
import binascii
import ipaddress
import os
import re
import subprocess
import sys
from urllib.parse import urlsplit, urlunsplit


def normalize_host(host):
    try:
        return str(ipaddress.ip_address(host))
    except ValueError:
        labels = host.rstrip(".").split(".")
        if (
            not host
            or len(host) > 253
            or all(part.isdecimal() for part in labels)
            or any(
                not re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?", label)
                for label in labels
            )
        ):
            raise ValueError("expected a valid host or IP address") from None
        return host.lower()


def normalize_port(parts, default):
    if parts.netloc.endswith(":"):
        raise ValueError("expected a port from 1 to 65535")
    port = parts.port
    if port is None:
        return default
    if port < 1:
        raise ValueError("expected a port from 1 to 65535")
    return port


def authority(parts, default):
    if not parts.hostname or parts.username is not None or parts.password is not None:
        raise ValueError("expected a host without credentials")
    host = normalize_host(parts.hostname)
    if ":" in host:
        if not re.fullmatch(r"\[[^\]]+\](?::[0-9]+)?", parts.netloc):
            raise ValueError("expected a bracketed IPv6 address with an optional port")
        host = f"[{host}]"
    port = normalize_port(parts, default)
    return f"{host}:{port}" if port else host


def native_address(value, default):
    if re.search(r"[\s/?#\\]", value):
        raise ValueError("expected a host with an optional port")
    return authority(urlsplit("//" + value), default)


def api_address(value):
    if re.search(r"[\s?#\\]", value):
        raise ValueError("expected an HTTPS URL without a query or fragment")
    parts = urlsplit(value)
    if parts.scheme != "https":
        raise ValueError("expected an HTTPS URL")
    return urlunsplit(("https", authority(parts, None), parts.path.rstrip("/"), "", ""))


def public_key(value):
    try:
        data = base64.b64decode(value, validate=True)
    except binascii.Error:
        raise ValueError("expected a Base64-encoded 32-byte public key") from None
    if len(data) != 32 or base64.b64encode(data).decode() != value:
        raise ValueError("expected a Base64-encoded 32-byte public key")
    return value


def main(argv):
    if not argv:
        raise SystemExit("Expected a native build command")
    env = os.environ.copy()
    fields = {
        "CAMELLIA_CLIENT_ID_SERVER": lambda value: native_address(value, 21116),
        "CAMELLIA_CLIENT_RELAY_SERVER": lambda value: native_address(value, 21117),
        "CAMELLIA_CLIENT_API_SERVER": api_address,
        "CAMELLIA_CLIENT_RS_PUB_KEY": public_key,
    }
    for name, normalize in fields.items():
        value = env.pop(name, "").strip()
        if not value:
            continue
        try:
            env[name] = normalize(value)
        except ValueError:
            # Some parsers include the supplied input in their error.
            raise SystemExit(f"{name}: invalid service configuration") from None
    return subprocess.run(argv, env=env, check=False).returncode


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
