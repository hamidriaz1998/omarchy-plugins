import importlib.util
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest import mock

spec = importlib.util.spec_from_file_location("usage", Path(__file__).with_name("usage.py"))
usage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(usage)


class UsageTest(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.TemporaryDirectory()
        self.addCleanup(self.home.cleanup)
        root = Path(self.home.name)
        env = mock.patch.dict(os.environ, {"CLAUDE_CONFIG_DIR": str(root), "XDG_STATE_HOME": str(root),
                                           "XDG_DATA_HOME": str(root)})
        env.start()
        self.addCleanup(env.stop)
        self.credentials = root / ".credentials.json"

    def login(self, expires):
        self.credentials.write_text(json.dumps(
            {"claudeAiOauth": {"accessToken": "t", "expiresAt": expires, "subscriptionType": "<b>pro"}}))

    def test_markup_is_stripped_and_percent_is_bounded(self):
        self.login(9e15)
        reply = {"limits": [{"kind": "other", "percent": 400, "resets_at": None,
                             "scope": {"model": {"display_name": "<img src=x>"}}}]}
        with mock.patch.object(usage, "fetch", return_value=reply):
            claude = usage.collect(0)["providers"][0]
        self.assertNotRegex(claude["plan"] + claude["windows"][0]["scope"], r"[<>=]")
        self.assertEqual(claude["windows"][0]["percent"], 100)

    def test_expired_token_keeps_last_values_without_a_request_or_write(self):
        self.login(9e15)
        with mock.patch.object(usage, "fetch", return_value={"limits": [{"kind": "session", "percent": 7}]}):
            usage.collect(0)
        self.login(1)
        before = self.credentials.read_text()
        with mock.patch.object(usage, "fetch") as fetch:
            claude = usage.collect(0)["providers"][0]
        fetch.assert_not_called()
        self.assertEqual((claude["status"], claude["windows"][0]["percent"]), ("expired", 7))
        self.assertEqual(self.credentials.read_text(), before)

    def test_claude_resets_keep_only_usable_grants_and_name_what_they_clear(self):
        grant = {"resets_left": 1, "usable_now": True, "clears": ["five_hour", "seven_day"],
                 "ends_at": "2026-10-22T16:00:00+00:00", "label": "<b>x"}
        block = {"eligible": True, "grants": [grant, {**grant, "resets_left": 0}, {**grant, "paused": True}]}
        self.assertEqual(usage.claude_resets(block), [{"count": 1, "clears": "both", "expires": 1792684800}])
        self.assertEqual(usage.claude_resets({**block, "eligible": False}), [])

    def test_codex_resets_read_scope_from_the_title_and_survive_a_failed_detail_call(self):
        reply = {"rate_limit_reset_credits": {"available_count": 2}}
        credits = [{"status": "available", "title": "Full reset (Weekly + 5 hr)"},
                   {"status": "available", "title": "Weekly reset"},
                   {"status": "redeemed", "title": "5 hr reset"}]
        with mock.patch.object(usage, "fetch", return_value={"credits": credits}):
            self.assertEqual(sorted(r["clears"] for r in usage.codex_resets(reply, {})), ["both", "weekly"])
        with mock.patch.object(usage, "fetch", side_effect=TimeoutError):
            self.assertEqual(usage.codex_resets(reply, {}), [{"count": 2, "expires": 0, "clears": "other"}])

    def test_missing_logins(self):
        states = [p["status"] for p in usage.collect(0)["providers"]]
        self.assertEqual(states, ["signed_out", "signed_out"])


if __name__ == "__main__":
    unittest.main()
