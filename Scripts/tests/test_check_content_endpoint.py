import contextlib
import io
import json
import sys
import unittest
from pathlib import Path
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import check_content_endpoint as endpoint  # noqa: E402


class EndpointTests(unittest.TestCase):
    def setUp(self):
        self.source = endpoint.build_manifest()
        self.response = MagicMock()
        self.response.status = 200
        self.response.geturl.return_value = endpoint.DEFAULT_URL
        self.response.headers.get_content_type.return_value = "application/json"

    def run_check(self, payload):
        self.response.read.return_value = payload
        log = io.StringIO()
        # Isolate HTTP and equality checks from the real calendar. Coverage
        # boundaries are exercised separately by FutureCoverageTests.
        with patch.object(endpoint.urllib.request, "urlopen") as request, \
             patch.object(endpoint, "require_future_coverage"), \
             patch.object(sys, "argv", ["check", "--match-source"]), \
             contextlib.redirect_stderr(log), contextlib.redirect_stdout(log):
            request.return_value.__enter__.return_value = self.response
            status = endpoint.main()
        self.response.read.assert_called_once_with(endpoint.MAXIMUM_BYTES + 1)
        return status, log.getvalue()

    def test_current_schedule_ignores_generation_timestamp(self):
        self.source["generatedAt"] = "2027-01-01T00:00:00Z"
        status, log = self.run_check(json.dumps(self.source).encode())
        self.assertEqual(status, 0, log)

    def test_valid_but_different_puzzle_fails(self):
        words = self.source["diagone"]["01/01/2027"]
        words[0], words[1] = words[1], words[0]
        status, log = self.run_check(json.dumps(self.source).encode())
        self.assertEqual(status, 1)
        self.assertIn("diagone: published schedule differs", log)

    def test_redirect_and_wrong_mime_type_fail(self):
        self.response.geturl.return_value = "https://example.org/puzzles.json"
        self.response.headers.get_content_type.return_value = "text/html"
        status, log = self.run_check(json.dumps(self.source).encode())
        self.assertEqual(status, 1)
        self.assertIn("unexpected final URL", log)
        self.assertIn("unexpected content type", log)

    def test_oversize_response_fails(self):
        status, log = self.run_check(b" " * (endpoint.MAXIMUM_BYTES + 1))
        self.assertEqual(status, 1)
        self.assertIn("manifest exceeds", log)


if __name__ == "__main__":
    unittest.main()
