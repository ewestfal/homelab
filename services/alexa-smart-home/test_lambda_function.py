"""Unit tests for the Alexa Smart Home bridge. Run: python3 -m unittest -v (in this directory)."""

import io
import json
import os
import unittest
import urllib.error
from unittest import mock

import lambda_function as lf

TOKEN = "secret-token-value-123"


def directive(namespace="Alexa.PowerController", name="TurnOn", scope_at="endpoint", version="3"):
    d = {
        "header": {
            "namespace": namespace,
            "name": name,
            "payloadVersion": version,
            "messageId": "m-1",
            "correlationToken": "corr-1",
        },
        "payload": {},
    }
    scope = {"type": "BearerToken", "token": TOKEN}
    if scope_at == "endpoint":
        d["endpoint"] = {"endpointId": "light#theater", "scope": scope}
    elif scope_at == "payload":
        d["payload"]["scope"] = scope
    elif scope_at == "grantee":
        d["payload"] = {"grant": {"type": "OAuth2.AuthorizationCode", "code": "c"}, "grantee": scope}
    return {"directive": d}


class FakeResponse(io.BytesIO):
    def __init__(self, status, body):
        super().__init__(body)
        self.status = status

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.close()


@mock.patch.dict(os.environ, {"BASE_URL": "https://ha.example.com/"}, clear=True)
class BridgeTests(unittest.TestCase):
    def call(self, event, response=None, raises=None):
        with mock.patch.object(lf._OPENER, "open") as opener, self.assertLogs(level="INFO") as logs:
            if raises is not None:
                opener.side_effect = raises
            else:
                opener.return_value = response
            result = lf.lambda_handler(event, None)
        # The token must never reach the logs, whatever happened.
        self.assertNotIn(TOKEN, "\n".join(logs.output))
        return result, opener

    def test_forwards_and_returns_home_assistant_response(self):
        reply = {"event": {"header": {"name": "Response"}}}
        result, opener = self.call(directive(), FakeResponse(200, json.dumps(reply).encode()))
        self.assertEqual(result, reply)
        request = opener.call_args.args[0]
        self.assertEqual(request.full_url, "https://ha.example.com/api/alexa/smart_home")
        self.assertEqual(request.get_header("Authorization"), f"Bearer {TOKEN}")
        self.assertEqual(json.loads(request.data), directive())

    def test_token_locations(self):
        for where in ("endpoint", "payload", "grantee"):
            with self.subTest(where=where):
                result, opener = self.call(directive(scope_at=where), FakeResponse(200, b"{}"))
                self.assertEqual(opener.call_args.args[0].get_header("Authorization"), f"Bearer {TOKEN}")

    def test_missing_token(self):
        result, opener = self.call(directive(scope_at=None))
        opener.assert_not_called()
        self.assertEqual(result["event"]["payload"]["type"], "INVALID_AUTHORIZATION_CREDENTIAL")
        self.assertEqual(result["event"]["header"]["correlationToken"], "corr-1")

    def test_rejected_token_maps_to_invalid_credential(self):
        for code in (401, 403):
            with self.subTest(code=code):
                err = urllib.error.HTTPError("u", code, "no", {}, io.BytesIO(b""))
                result, _ = self.call(directive(), raises=err)
                self.assertEqual(result["event"]["payload"]["type"], "INVALID_AUTHORIZATION_CREDENTIAL")
                self.assertEqual(result["event"]["endpoint"], {"endpointId": "light#theater"})

    def test_server_error(self):
        err = urllib.error.HTTPError("u", 500, "boom", {}, io.BytesIO(b""))
        result, _ = self.call(directive(), raises=err)
        self.assertEqual(result["event"]["payload"]["type"], "INTERNAL_ERROR")

    def test_unreachable(self):
        result, _ = self.call(directive(), raises=urllib.error.URLError("timed out"))
        self.assertEqual(result["event"]["payload"]["type"], "BRIDGE_UNREACHABLE")

    def test_accept_grant_errors_use_authorization_namespace(self):
        err = urllib.error.HTTPError("u", 500, "boom", {}, io.BytesIO(b""))
        result, _ = self.call(directive("Alexa.Authorization", "AcceptGrant", "grantee"), raises=err)
        self.assertEqual(result["event"]["header"]["namespace"], "Alexa.Authorization")

    def test_rejects_other_payload_versions(self):
        result, opener = self.call(directive(version="2"))
        opener.assert_not_called()
        self.assertEqual(result["event"]["payload"]["type"], "INVALID_DIRECTIVE")

    def test_refuses_non_https_base_url(self):
        with mock.patch.dict(os.environ, {"BASE_URL": "http://ha.example.com"}):
            result, opener = self.call(directive())
        opener.assert_not_called()
        self.assertEqual(result["event"]["payload"]["type"], "INTERNAL_ERROR")

    def test_no_redirects_and_tls_verification(self):
        self.assertTrue(lf._TLS.check_hostname)
        self.assertEqual(lf._TLS.verify_mode, lf.ssl.CERT_REQUIRED)
        self.assertIsNone(lf._NoRedirect().redirect_request(None, None, 302, "", {}, "https://evil"))


if __name__ == "__main__":
    unittest.main()
