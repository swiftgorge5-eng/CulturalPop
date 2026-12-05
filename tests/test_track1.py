import io
from contextlib import redirect_stdout
import os
import subprocess
import sys
import unittest
from unittest.mock import patch

import test_server
from scripts import verify_track1


class Track1Tests(unittest.TestCase):
    def setUp(self):
        self.http = test_server.ServerTests()
        self.http.setUp()
        self.addCleanup(self.http.tearDown)
        host, port = self.http.server.server_address
        self.origin = verify_track1.base_url(f"http://{host}:{port}/", local=True)

    def test_verification_endpoint_needs_token(self):
        self.assertEqual(self.http.request("GET", "/v1/verification", auth=False)[0], 401)
        self.assertEqual(self.http.request("GET", "/v1/verification")[0], 200)

    def test_real_http_preview_verifier_never_calls_provider(self):
        with patch("cloud.index.call_maas") as provider:
            receipt = verify_track1.verify(self.origin, self.http.server.token)
            self.assertEqual(receipt["demoAssets"], "reachable")
            self.assertEqual(receipt["catalogSource"], "local")
            self.assertFalse(receipt["realCallPerformed"])
            with self.assertRaisesRegex(ValueError, "not RDS"):
                verify_track1.verify(self.origin, self.http.server.token, require_rds=True)
            with self.assertRaisesRegex(ValueError, "no request sent"):
                verify_track1.verify(self.origin, self.http.server.token, call_live=True)
            provider.assert_not_called()

    def test_live_verifier_emits_request_id_without_secrets(self):
        self.http.server.live = True
        from cloud import index
        sample = index.ModelResult({"regions": []}, index.MODEL_NAME, "mock-completion", {})
        with patch.object(index, "configured_key", return_value="mock-key"), \
             patch.object(index, "call_maas", return_value=sample) as provider, redirect_stdout(io.StringIO()):
            receipt = verify_track1.verify(self.origin, self.http.server.token, call_live=True)
        provider.assert_called_once()
        self.assertTrue(receipt["realCallPerformed"])
        self.assertEqual(receipt["result"], "no_reliable_information")
        self.assertTrue(receipt["requestId"])
        self.assertNotIn("mock-key", str(receipt))
        self.assertNotIn(self.http.server.token, str(receipt))

    def test_only_https_origins_and_explicit_loopback(self):
        for invalid in ("http://example.com", "https://user@example.com", "https://example.com/v1", "https://example.com/?token=abc"):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                verify_track1.base_url(invalid, local=True)

    def test_service_missing_secrets_fails_without_prompt(self):
        env = os.environ.copy()
        env["CULTURALPOP_CATALOG_SOURCE"] = "local"
        env.pop("MAAS_API_KEY", None)
        result = subprocess.run([sys.executable, "-m", "cloud.server", "--service", "--live"],
                                env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL, timeout=5)
        self.assertEqual(result.returncode, 2)
        self.assertIn("server secret store", result.stderr)
        self.assertNotIn("hidden; server memory", result.stderr)
