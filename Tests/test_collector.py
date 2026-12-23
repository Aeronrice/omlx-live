"""Offline tests with generated metrics and no access to local oMLX state."""
import json
import runpy
import tempfile
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest.mock import patch

cli = runpy.run_path(str(Path(__file__).resolve().parents[1] / "Resources/omlx-live"))


class PrefillTests(unittest.TestCase):
    def setUp(self):
        self.tracker = cli["EngineTracker"]("synthetic")

    def sample(self, ts, tokens, ms, *, decoding=False, prefilling=False):
        snap = cli["extract_snapshot"]({
            "metrics": {
                "prefill_input_tokens": tokens, "prefill_wall_ms": ms,
                "prefill_tokens_per_second": 1000 * tokens / ms if ms else None,
                "decode_output_tokens": ts * 120 if decoding else 0,
                "decode_wall_ms": ts * 1000 if decoding else 0,
                "decode_tokens_per_second": 120 if decoding else None,
            },
            "scheduler": {"prefilling": int(prefilling), "decoding": int(decoding)},
        })
        snap["ts"] = ts
        return self.tracker.update(snap, 5)

    def test_prefill_drops_out_of_live_grade_on_first_quiet_poll(self):
        self.sample(0, 0, 0, decoding=True)
        live = self.sample(1, 400, 200, decoding=True, prefilling=True)
        self.assertEqual(live["window"]["prefill_tps"], 2000)
        self.assertIn("prefill", cli["compute_live_grade"](live)["components"])
        for ts in (2, 3, 8):
            quiet = self.sample(ts, 400, 200, decoding=True)
            grade = cli["compute_live_grade"](quiet)
            self.assertEqual(quiet["window"]["prefill_tokens"], 0)
            self.assertIsNone(quiet["window"]["prefill_tps"])
            self.assertIsNone(grade["inputs"]["prefill_tps"])
            self.assertEqual(grade["components"], {"decode": 72})
            self.assertEqual(grade["score"], 72)
            payload = cli["build_json"]([{"snap": quiet, "grade": grade}], {}, ts)["engines"][0]
            self.assertIsNone(payload["prefill"]["window_tps"])
            self.assertEqual(payload["prefill"]["tokens_per_second"], 2000)
        self.assertEqual(list(self.tracker.prefill_hist), [2000])

    def test_prefill_uses_only_contiguous_progress_in_window(self):
        self.sample(0, 0, 0)
        self.sample(1, 400, 200, prefilling=True)
        self.assertEqual(self.sample(2, 700, 300)["window"]["prefill_tps"], 700 / .3)
        self.assertIsNone(self.sample(3, 700, 300)["window"]["prefill_tps"])
        # A short prefill can finish entirely between polls.
        burst = self.sample(4, 900, 500)
        self.assertEqual(burst["window"]["prefill_tokens"], 200)
        self.assertEqual(burst["window"]["prefill_tps"], 1000)
        self.assertEqual(cli["compute_live_grade"](burst)["inputs"]["prefill_tps"], 1000)
        self.assertEqual(self.sample(9, 1100, 550)["window"]["prefill_tps"], 4000)

    def test_initial_totals_incomplete_samples_and_reset_do_not_count(self):
        initial = self.sample(1, 500, 250)
        self.assertIsNone(cli["compute_live_grade"](initial)["score"])
        for ts, tokens, ms in [(2, 500, 250), (3, 500, 300), (4, 550, 300)]:
            sample = self.sample(ts, tokens, ms, prefilling=True)
            self.assertIsNone(sample["window"]["prefill_tps"])
            self.assertIsNone(cli["compute_live_grade"](sample)["score"])
        short = self.sample(5, 570, 310)
        self.assertEqual(short["window"]["prefill_tps"], 2000)
        self.assertIsNone(cli["compute_live_grade"](short)["score"])
        reset = self.sample(6, 200, 100)
        self.assertIsNone(reset["window"])
        self.assertIsNone(cli["compute_live_grade"](reset)["score"])


class LocalOnlyTests(unittest.TestCase):
    def test_config(self):
        read = cli["read_omlx_config"]
        with tempfile.TemporaryDirectory() as folder:
            config = Path(folder) / "settings.json"
            with patch.dict(read.__globals__, OMLX_SETTINGS=config):
                for host in ["localhost", "0.0.0.0", "::", "127.0.0.1"]:
                    config.write_text(json.dumps({"server": {"host": host, "port": 9001}}))
                    self.assertEqual(read(), ("http://127.0.0.1:9001", None))
                config.write_text('{"server":{"host":"::1"}}')
                self.assertEqual(read(), ("http://[::1]:8000", None))
                for host in ["example.invalid", "192.0.2.1", "127.0.0.1@example.invalid"]:
                    config.write_text(json.dumps({"server": {"host": host}}))
                    self.assertEqual(read(), ("", None))

    def test_remote_endpoints_never_sent(self):
        with patch.object(cli["LOCAL_HTTP"], "open") as send:
            for url in ("https://example.invalid", "http://example.invalid/",
                        "http://127.0.0.1@example.invalid/", "file:///etc/hosts"):
                with self.assertRaises(ValueError):
                    cli["http_json"](url)
            send.assert_not_called()

    def test_local_requests_do_not_follow_redirects_or_use_proxies(self):
        opener = cli["LOCAL_HTTP"]
        redirectors = [h for h in opener.handlers if isinstance(h, urllib.request.HTTPRedirectHandler)]
        self.assertEqual(len(redirectors), 1)
        self.assertIsNone(redirectors[0].redirect_request(None, None, 302, "", {}, "https://example.invalid"))
        self.assertFalse(any(isinstance(h, urllib.request.ProxyHandler) and h.proxies for h in opener.handlers))

    def test_error_redaction(self):
        err = urllib.error.HTTPError("http://127.0.0.1", 401, "do not display", {}, None)
        with patch.object(cli["LOCAL_HTTP"], "open", side_effect=err):
            result = cli["omlx_loaded_models"]("http://127.0.0.1", None)
        self.assertEqual(result["error"], "HTTP 401")
        self.assertNotIn("do not display", json.dumps(result))

    def test_live_window_and_reset(self):
        tracker = cli["EngineTracker"]("demo")
        def sample(ts, tokens):
            snap = cli["extract_snapshot"]({
                "metrics": {"decode_output_tokens": tokens, "decode_wall_ms": tokens * 8,
                            "drafted_tokens": tokens, "accepted_draft_tokens": tokens // 2},
                "scheduler": {"decode_batches": tokens // 4}
            })
            snap["ts"] = ts
            return tracker.update(snap, 5)
        self.assertIsNone(sample(1, 0)["window"])
        sample2 = sample(2, 100)
        self.assertEqual(sample2["window"]["decode_tps"], 125)
        self.assertEqual(sample2["window"]["draft_acceptance_rate"], .5)
        self.assertEqual(cli["compute_live_grade"](sample2)["basis"], "窗口")
        self.assertIsNone(sample(3, 1)["window"])

    def test_status_payload_does_not_copy_request_content(self):
        snap = cli["extract_snapshot"]({"active_requests": [{"phase": "decode", "prompt": "synthetic-phrase"}]})
        self.assertNotIn("synthetic-phrase", json.dumps(snap))


if __name__ == "__main__":
    unittest.main()
