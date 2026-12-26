"""Offline tests with generated metrics and no access to local oMLX state."""
import json
import runpy
import tempfile
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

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


class NativeRuntimeTests(unittest.TestCase):
    def setUp(self):
        self.collect = cli["collect"]
        self.trackers = {}
        self.model = {"id": "Demo/Test + γ", "loaded": True, "engine_type": "vlm",
                      "external_engine": None, "max_context_window": 32768, "max_tokens": 4096,
                      "actual_size": 2000000, "estimated_size": 2200000, "model_path": "private-path"}
        self.models = [self.model]
        self.live = {"id": self.model["id"], "active_requests": 1, "waiting_requests": 2,
                     "generating": [{"request_id": "private-id", "generated_tokens": 65, "prompt_tokens": 100,
                                     "tokens_per_second": 120, "elapsed_seconds": 0.5, "prompt": "private-text"}]}
        self.activity = [self.live]
        self.stats = {"total_requests": 0, "total_prompt_tokens": 0, "total_completion_tokens": 0,
                      "total_cached_tokens": 0, "avg_generation_tps": 0, "avg_prefill_tps": 0}
        self.urls = []
        self.splash = []
        self.settings = {}
        self.now = 1

    def get(self, url, key, timeout):
        u = urlsplit(url)
        self.urls.append(u)
        if u.path == "/v1/models/status":
            return {"models": self.models}
        if u.path == "/admin/api/activity" and self.activity is not None:
            return {"active_models": {"models": self.activity}}
        if u.path == "/admin/api/stats" and self.stats is not None:
            return self.stats
        denied = urllib.error.HTTPError(url, 403, "private-error", {}, None)
        if denied.fp is not None:
            denied.close()
        raise denied

    def frame(self):
        with patch.dict(self.collect.__globals__, http_json=self.get,
                        discover_splash_engines=lambda *_: [dict(e) for e in self.splash]), \
                patch("time.monotonic", return_value=self.now):
            engines, info = self.collect("http://[::1]:8000", "private-key", self.settings, self.trackers, 5)
            payload = cli["build_json"](engines, info, self.now)
            lines, _ = cli["render_frame"](engines, info, 1, 5, self.now)
            self.screen = "\n".join(lines)
            self.assertNotIn("private-", json.dumps(payload, allow_nan=False) + self.screen)
            return payload["engines"]

    def test_first_request_uses_live_model_rates_and_redacts_raw_fields(self):
        self.live["generating"].append({"generated_tokens": 5, "tokens_per_second": 40})
        self.live["active_requests"] = 2
        self.activity.append({"id": "different", "generating": [{"tokens_per_second": 990}]})
        engine, = self.frame()
        self.assertIn("oMLX Runtime", self.screen)
        self.assertEqual(engine["runtime"], "omlx")
        self.assertEqual(engine["native"]["engine_type"], "vlm")
        self.assertEqual(engine["decode"]["window_tps"], 160)
        self.assertEqual(engine["live_grade"]["components"], {"decode": 88})
        self.assertEqual(engine["active_requests"][0]["age_ms"], 500)
        self.assertEqual(engine["scheduler"], {"active": 2, "queued": 2, "prefilling": 0, "decoding": 2})
        self.assertEqual(engine["requests"]["completed"], 0)
        self.assertEqual(engine["context_tokens"], 32768)
        self.assertEqual(engine["native"]["max_tokens"], 4096)
        self.assertEqual(engine["memory"]["current_bytes"], 2000000)
        self.assertIsNone(engine["draft_acceptance"])
        self.assertIsNone(engine["ttft_ms"])
        self.assertEqual(parse_qs(self.urls[-1].query), {"model": [self.model["id"]], "scope": ["session"]})

    def test_session_totals_are_cached_separately_and_never_used_as_live(self):
        self.frame()
        self.activity = [{"id": self.model["id"], "active_requests": 0, "waiting_requests": 0}]
        self.stats.update(total_requests=1, total_prompt_tokens=400, total_cached_tokens=100,
                          total_completion_tokens=200, avg_generation_tps=133, avg_prefill_tps=1800)
        self.now = 3
        self.assertEqual(self.frame()[0]["requests"]["completed"], 0)
        self.now = 6
        engine, = self.frame()
        self.assertEqual(sum(u.path == "/admin/api/stats" for u in self.urls), 2)
        self.assertEqual(engine["cache"]["token_hit_rate"], .25)
        self.assertEqual(engine["prefill"]["input_tokens"], 300)
        self.assertEqual(engine["decode"]["tokens_per_second"], 133)
        self.assertIsNone(engine["decode"]["window_tps"])
        self.assertIsNone(engine["prefill"]["window_tps"])
        self.assertIsNone(engine["live_grade"]["score"])
        self.models = []
        self.assertEqual(self.frame(), [])
        self.assertFalse(self.trackers)

    def test_prefill_progress_stops_on_repeated_chunk_and_resets_across_requests(self):
        row = {"request_id": "private-first", "processed": 80, "total": 1024, "speed": 2000, "elapsed": .2}
        self.live["prefilling"] = [row]
        engine, = self.frame()
        self.assertEqual(engine["prefill"]["window_tps"], 2000)
        self.assertNotIn("prefill", engine["live_grade"]["components"])
        self.now += 1
        row["processed"] = 140
        self.assertIn("prefill", self.frame()[0]["live_grade"]["components"])
        self.now += 1
        quiet, = self.frame()
        self.assertIsNone(quiet["prefill"]["window_tps"])
        self.assertNotIn("prefill", quiet["live_grade"]["components"])
        self.assertIsNone(quiet["active_requests"][-1]["tokens_per_second"])
        row["processed"] = 230
        self.assertNotIn("prefill", self.frame()[0]["live_grade"]["components"])
        row.update(request_id="private-next", processed=100)
        self.assertNotIn("prefill", self.frame()[0]["live_grade"]["components"])
        self.now += 6
        row.update(processed=160)
        self.assertNotIn("prefill", self.frame()[0]["live_grade"]["components"])
        self.live.pop("prefilling")
        self.assertIsNone(self.frame()[0]["prefill"]["window_tps"])

    def test_loading_and_partial_permissions_show_model_without_fake_counters(self):
        self.model.update(loaded=False, is_loading=True, actual_size=None)
        self.live.update(loading_elapsed_seconds=1.5, loading_remaining_seconds_estimate=2.0)
        loading, = self.frame()
        self.assertFalse(loading["ready"])
        self.assertEqual(loading["native"]["loading_elapsed_seconds"], 1.5)
        self.assertEqual(loading["memory"], {"current_bytes": None, "estimated_bytes": 2200000})
        self.assertIsNone(loading["decode"]["window_tps"])
        self.assertFalse(any(u.path == "/admin/api/stats" for u in self.urls))
        self.model.update(loaded=True, is_loading=False)
        self.stats = None
        self.assertEqual(self.frame()[0]["decode"]["window_tps"], 120)
        self.activity = None
        restricted, = self.frame()
        self.assertFalse(restricted["native"]["activity_available"])
        self.assertIsNone(restricted["scheduler"]["active"])
        self.assertIsNone(restricted["requests"]["completed"])
        self.assertIsNone(restricted["decode"]["window_tps"])
        self.assertIsNone(restricted["live_grade"]["score"])
        self.assertEqual(restricted["context_tokens"], 32768)

    def test_mixed_models_exclude_profiles_helpers_and_splash(self):
        self.splash = [{"model": "SplashDemo", "pid": 1, "port": 9000, "status": {"ready": True}}]
        self.models.extend([
            {"id": "SplashDemo", "loaded": True}, {"id": "external", "loaded": True, "external_engine": "splash"},
            {"id": "loading", "is_loading": True}, {"id": "profile", "loaded": True, "source_model_id": self.model["id"]},
            {"id": "helper", "loaded": True, "is_helper": True}, {"id": "other", "loaded": True},
            {"id": "converter", "engine_type": "markitdown", "loaded": True},
            {"id": "loadingGGUF", "model_format": "gguf", "is_loading": True},
        ])
        self.settings = {"loading": {"external_engine": "splash"}}
        self.activity.append({"id": "other", "generating": [{"generated_tokens": 12, "tokens_per_second": 35}]})
        engines = self.frame()
        self.assertEqual([e["runtime"] for e in engines], ["splash", "omlx", "omlx"])
        self.assertEqual([e["decode"]["window_tps"] for e in engines], [None, 120, 35])
        self.assertEqual(len(self.trackers), 3)
        self.assertEqual(sum(u.path == "/admin/api/activity" for u in self.urls), 1)
        self.models = [{"id": "SplashDemo", "loaded": True, "external_engine": "splash"}]
        self.urls.clear()
        self.assertEqual(self.frame()[0]["runtime"], "splash")
        self.assertEqual([u.path for u in self.urls], ["/v1/models/status"])

    def test_tier_uses_displayed_score_at_rounding_boundaries(self):
        for speed, score, tier in [(159.9, 88.0, "S+"), (159.8, 87.9, "S"), (124.9, 74.0, "S"),
                                   (94.5, 58.0, "A"), (64.94, 40.0, "B")]:
            with self.subTest(speed=speed):
                self.live["generating"][0]["tokens_per_second"] = speed
                grade = self.frame()[0]["live_grade"]
                self.assertEqual((grade["score"], grade["tier"]), (score, tier))
                self.assertIn(f"[{tier}]", self.screen)
                self.assertIn(f"{score:.1f} 分", self.screen)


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
