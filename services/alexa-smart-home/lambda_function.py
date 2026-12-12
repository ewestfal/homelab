"""Alexa Smart Home skill -> Home Assistant bridge (AWS Lambda, Python standard library only).

Forwards each Alexa Smart Home directive (payload version 3) to Home Assistant's
/api/alexa/smart_home endpoint and returns Home Assistant's response to Alexa.

Authentication: Alexa includes the OAuth access token it obtained through account linking with
Home Assistant in every directive. This function passes that token through as a bearer token
and holds no credentials of its own. There is deliberately no long-lived-token or debug mode.

Logging: only the directive's namespace and name, the HTTP status and the duration are logged.
Tokens, request bodies and response bodies are never logged.

Configuration (environment variables):
  BASE_URL            Home Assistant's public HTTPS URL, e.g. https://ha.example.com (required)
  HA_TIMEOUT_SECONDS  timeout for the call to Home Assistant (default 6; keep it below the
                      function timeout)
"""

import json
import logging
import os
import ssl
import time
import urllib.error
import urllib.request
import uuid

LOG = logging.getLogger()
LOG.setLevel(logging.INFO)

API_PATH = "/api/alexa/smart_home"

# Verify certificates against the system trust store; never disabled.
_TLS = ssl.create_default_context()


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """Refuse redirects so the bearer token is only ever sent to BASE_URL."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


_OPENER = urllib.request.build_opener(urllib.request.HTTPSHandler(context=_TLS), _NoRedirect())


def _find_token(directive):
    """Return the bearer token from wherever this directive type carries it, or None.

    Most directives: endpoint.scope. Discovery: payload.scope. AcceptGrant: payload.grantee.
    """
    for path in (("endpoint", "scope"), ("payload", "grantee"), ("payload", "scope")):
        node = directive
        for key in path:
            node = node.get(key) if isinstance(node, dict) else None
        if isinstance(node, dict) and node.get("type") == "BearerToken" and node.get("token"):
            return node["token"]
    return None


def _error(directive, error_type, message):
    """Build an Alexa ErrorResponse for the given directive."""
    header = directive.get("header", {}) if isinstance(directive, dict) else {}
    namespace = header.get("namespace")
    event = {
        "header": {
            "namespace": "Alexa.Authorization" if namespace == "Alexa.Authorization" else "Alexa",
            "name": "ErrorResponse",
            "messageId": str(uuid.uuid4()),
            "payloadVersion": "3",
        },
        "payload": {"type": error_type, "message": message},
    }
    if header.get("correlationToken"):
        event["header"]["correlationToken"] = header["correlationToken"]
    endpoint = directive.get("endpoint") if isinstance(directive, dict) else None
    if isinstance(endpoint, dict) and endpoint.get("endpointId"):
        event["endpoint"] = {"endpointId": endpoint["endpointId"]}
    return {"event": event}


def lambda_handler(event, context):
    started = time.monotonic()
    directive = event.get("directive") if isinstance(event, dict) else None
    if not isinstance(directive, dict):
        LOG.warning("rejected: request has no directive")
        return _error({}, "INVALID_DIRECTIVE", "Missing directive")

    header = directive.get("header", {})
    label = f"{header.get('namespace', '?')}.{header.get('name', '?')}"

    if header.get("payloadVersion") != "3":
        LOG.warning("rejected %s: unsupported payload version", label)
        return _error(directive, "INVALID_DIRECTIVE", "Only payload version 3 is supported")

    base_url = os.environ.get("BASE_URL", "").rstrip("/")
    if not base_url.startswith("https://"):
        LOG.error("rejected %s: BASE_URL is missing or not https", label)
        return _error(directive, "INTERNAL_ERROR", "Bridge is misconfigured")

    token = _find_token(directive)
    if token is None:
        LOG.warning("rejected %s: no bearer token", label)
        return _error(directive, "INVALID_AUTHORIZATION_CREDENTIAL", "Missing access token")

    request = urllib.request.Request(
        base_url + API_PATH,
        data=json.dumps(event).encode("utf-8"),
        method="POST",
        headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"},
    )
    timeout = float(os.environ.get("HA_TIMEOUT_SECONDS", "6"))

    try:
        with _OPENER.open(request, timeout=timeout) as response:
            status = response.status
            body = response.read()
    except urllib.error.HTTPError as err:
        status = err.code
        err.close()
        elapsed = int((time.monotonic() - started) * 1000)
        LOG.warning("%s -> HTTP %s (%d ms)", label, status, elapsed)
        if status in (401, 403):
            return _error(directive, "INVALID_AUTHORIZATION_CREDENTIAL", "Home Assistant rejected the token")
        return _error(directive, "INTERNAL_ERROR", f"Home Assistant returned HTTP {status}")
    except (urllib.error.URLError, TimeoutError, OSError) as err:
        elapsed = int((time.monotonic() - started) * 1000)
        LOG.warning("%s -> unreachable: %s (%d ms)", label, type(err).__name__, elapsed)
        return _error(directive, "BRIDGE_UNREACHABLE", "Home Assistant is unreachable")

    elapsed = int((time.monotonic() - started) * 1000)
    try:
        result = json.loads(body)
    except ValueError:
        LOG.warning("%s -> HTTP %s, invalid JSON (%d ms)", label, status, elapsed)
        return _error(directive, "INTERNAL_ERROR", "Home Assistant returned an invalid response")

    LOG.info("%s -> HTTP %s (%d ms)", label, status, elapsed)
    return result
