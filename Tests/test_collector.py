"""Offline tests with generated metrics and no access to local oMLX state."""
import hashlib
import io
import json
import os
import runpy
import socket
import sys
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

    def test_json_window_keeps_only_current_counters_and_tolerates_timer_jitter(self):
        self.tracker = cli["EngineTracker"]("json", trends=False)
        for t in range(500):
            self.sample(t, 400 * t, 200 * t)
        self.assertEqual(len(self.tracker.samples), 6)
        self.assertTrue(all(set(s) == {"ts", "counters"} for s in self.tracker.samples))
        self.assertFalse(hasattr(self.tracker, "prefill_hist"))
        self.assertEqual(self.sample(504.001, 200000, 100000)["window"]["prefill_tps"], 2000)
        self.assertIsNone(self.sample(514, 200400, 100200)["window"])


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

    def test_prefill_resumes_from_last_count_after_activity_outage(self):
        row = {"request_id": "same", "processed": 512, "total": 2048, "speed": 2000}
        self.live.update(generating=[], prefilling=[row])
        self.assertIn("prefill", self.frame()[0]["live_grade"]["components"])
        self.now += 1
        self.activity = None
        self.assertFalse(self.frame()[0]["native"]["activity_available"])
        self.activity = [self.live]
        for processed, speed, graded in [(512, None, False), (576, 2000, False), (640, 2000, True)]:
            with self.subTest(processed=processed):
                self.now += 1
                row["processed"] = processed
                engine, = self.frame()
                self.assertEqual(engine["prefill"]["window_tps"], speed)
                self.assertEqual("prefill" in engine["live_grade"]["components"], graded)

    def test_tier_uses_displayed_score_at_rounding_boundaries(self):
        for speed, score, tier in [(159.9, 88.0, "S+"), (159.8, 87.9, "S"), (124.9, 74.0, "S"),
                                   (94.5, 58.0, "A"), (64.94, 40.0, "B")]:
            with self.subTest(speed=speed):
                self.live["generating"][0]["tokens_per_second"] = speed
                grade = self.frame()[0]["live_grade"]
                self.assertEqual((grade["score"], grade["tier"]), (score, tier))
                self.assertIn(f"[{tier}]", self.screen)
                self.assertIn(f"{score:.1f} 分", self.screen)

    def process_frame(self, by_port):
        lines = [(port, f"server.server --serve-record mock --model {name} --port {port}")
                 for port, (name, _) in by_port.items()]

        def get(url, key, timeout):
            u = urlsplit(url)
            if u.path == "/status":
                return by_port[u.port][1]
            return self.get(url, key, timeout)

        with patch.dict(self.collect.__globals__, http_json=get, proc_lines=lambda: lines, proc_env_key=lambda _: None,
                        proc_identity=lambda pid, port: (pid, port)):
            engines, info = self.collect("http://127.0.0.1:8000", None, {}, self.trackers, 5)
            cli["render_frame"](engines, info, 1, 5, self.now)
            return {e["port"]: e for e in cli["build_json"](engines, info, self.now)["engines"]}

    def test_splash_staging_hash_disambiguates_models_with_same_slug_and_native_prefix(self):
        self.model["id"] = self.live["id"] = "A"
        statuses = {}
        for port, mid in [(9001, "A+B"), (9002, "A/B")]:
            self.models.append({"id": mid, "loaded": True, "external_engine": "splash"})
            name = "omlx/A-B-" + hashlib.sha1(mid.encode()).hexdigest()[:8]
            statuses[port] = (name, {"ready": True})
        engines = self.process_frame(statuses)
        self.assertEqual({port: (e["runtime"], e["model"]) for port, e in engines.items()},
                         {8000: ("omlx", "A"), 9001: ("splash", "A+B"), 9002: ("splash", "A/B")})

    def test_malformed_splash_status_does_not_interrupt_other_engines(self):
        self.models.extend({"id": mid, "loaded": True, "external_engine": "splash"} for mid in ("Bad", "Good"))
        for bad in [[], {"active_requests": [None]}, {"metrics": {"ttft_ms": {"p95": "invalid"}}},
                    {"metrics": {"decode_output_tokens": "invalid"}, "scheduler": {"decode_batches": 2}}]:
            with self.subTest(status=bad):
                engines = self.process_frame({9001: ("omlx/Bad-12345678", bad),
                                              9002: ("omlx/Good-12345678", {"ready": True})})
                self.assertTrue(engines[9001]["error"])
                self.assertTrue(engines[9002]["ready"])
                self.assertEqual(engines[8000]["decode"]["window_tps"], 120)

    def test_slow_stats_share_two_second_budget_without_starving_models(self):
        self.models = [{"id": mid, "loaded": True} for mid in ("A", "B", "C")]
        self.stats["total_requests"] = 1
        observed, timeouts = set(), []

        def get(url, key, timeout):
            if urlsplit(url).path == "/admin/api/stats":
                timeouts.append((timeout, start + 2 - self.now))
                self.now += min(timeout, 1.25)
                if timeout < 1.25:
                    raise TimeoutError()
            return self.get(url, key, timeout)

        with patch.dict(self.collect.__globals__, http_json=get, proc_lines=lambda: []), \
                patch("time.monotonic", side_effect=lambda: self.now):
            for _ in range(6):
                start = self.now
                engines, _ = self.collect("http://127.0.0.1:8000", None, {}, self.trackers, 5)
                observed.update(e["model"] for e in engines if e["snap"]["requests"]["completed"] == 1)
                self.now += 3
        with self.subTest(check="all models refreshed"):
            self.assertEqual(observed, {"A", "B", "C"})
        with self.subTest(check="remaining budget"):
            for timeout, remaining in timeouts:
                self.assertGreater(timeout, 0)
                self.assertLessEqual(timeout, remaining)

    def test_invalid_model_list_is_an_outage_and_recovery_sets_a_new_baseline(self):
        self.live.update(generating=[], prefilling=[{"request_id": "a", "processed": 512, "speed": 1000}])
        self.assertEqual(self.frame()[0]["prefill"]["window_tps"], 1000)
        for bad in [{}, {"models": None}, {"models": [{}]}, {"models": [{"id": "missing-state"}]}]:
            with patch.dict(self.collect.__globals__, http_json=lambda *a, **k: bad, proc_lines=lambda: []):
                engines, info = self.collect("http://[::1]:8000", None, {}, self.trackers, 5)
                self.assertFalse(info["ok"])
                self.assertFalse(engines)
        self.live["prefilling"][0]["processed"] = 1024
        self.assertIsNone(self.frame()[0]["prefill"]["window_tps"])

    def test_idle_and_native_use_only_api_and_splash_rescans_on_change(self):
        discovery = cli["SplashDiscovery"]()
        scans = []
        port = 8123
        def processes():
            scans.append(self.now)
            name = cli["splash_repo_id"]("Test")
            return [(port, f"server.server --serve-record demo --model {name} --port {port}")]

        def get(url, key, timeout):
            if urlsplit(url).path == "/status":
                if urlsplit(url).port != port:
                    raise ConnectionRefusedError()
                return {"ready": True}
            return self.get(url, key, timeout)

        def tick():
            self.now += 1
            engines, info = self.collect("http://127.0.0.1:8000", None, {}, self.trackers, 5, discovery, False)
            cli["render_frame"](engines, info, 1, 5, self.now)
            return cli["build_json"](engines, info, self.now)["engines"]

        with patch.dict(self.collect.__globals__, http_json=get, proc_lines=processes, proc_env_key=lambda _: None,
                        proc_identity=lambda pid, port: (pid, port)), \
                patch("time.monotonic", side_effect=lambda: self.now):
            self.models = []
            for _ in range(60):
                self.assertEqual(tick(), [])
            self.models = [self.model]
            for _ in range(60):
                self.assertEqual(tick()[0]["runtime"], "omlx")
            self.assertFalse(scans)
            self.models.append({"id": "Test", "loaded": True, "external_engine": "splash"})
            for _ in range(10):
                self.assertEqual(tick()[0]["port"], port)
            self.assertEqual(len(scans), 1)
            port = 8124
            self.assertTrue(tick()[0]["error"])
            self.assertEqual(tick()[0]["port"], port)
            self.assertEqual(len(scans), 2)
            self.models.pop()
            self.assertEqual([e["runtime"] for e in tick()], ["omlx"])

    def test_splash_credentials_follow_only_the_verified_listener(self):
        discovery = cli["SplashDiscovery"]()
        info = {"ok": True, "loaded": [{"id": "Test", "external_engine": "splash"}]}
        scans, reads, sent = [], [], []
        started, port = 10, 8123

        def processes():
            scans.append(self.now)
            return [(42, f"server.server --serve-record demo --model omlx/Test --port {port}")]

        def identity(pid, expected_port):
            if expected_port != port or started is None:
                raise ProcessLookupError()
            return started

        def key(pid):
            reads.append(pid)
            return f"synthetic-{started}"

        def get(url, key, timeout):
            sent.append((urlsplit(url).port, key))
            return {"ready": True}

        def tick():
            self.now += 1
            return cli["discover_splash_engines"](info, {}, discovery)

        with patch.dict(self.collect.__globals__, proc_lines=processes, proc_identity=identity,
                        proc_env_key=key, http_json=get), patch("time.monotonic", side_effect=lambda: self.now):
            for _ in range(90):
                self.assertNotIn("synthetic-", json.dumps(tick()))
            self.assertEqual((len(scans), len(reads), len(sent)), (1, 1, 90))
            started = 20
            self.assertTrue(tick()[0]["error"])
            self.assertEqual(len(sent), 90)
            tick()
            self.assertEqual(sent[-1], (8123, "synthetic-20"))
            port = 8124
            self.assertTrue(tick()[0]["error"])
            self.assertEqual(len(sent), 91)
            tick()
            self.assertEqual(sent[-1], (8124, "synthetic-20"))
            self.assertEqual((len(scans), len(reads)), (3, 3))
            started = None
            self.assertTrue(tick()[0]["error"])
            self.assertFalse(discovery.credentials)
            self.assertEqual(len(sent), 92)
            info["loaded"] = []
            self.assertFalse(tick())

    def test_splash_identity_change_during_key_read_never_sends_credentials(self):
        discovery = cli["SplashDiscovery"]()
        info = {"ok": False, "loaded": []}
        lines = [(42, "server.server --serve-record demo --model omlx/Test --port 8123")]
        started = iter((10, 20))
        sent = []
        with patch.dict(self.collect.__globals__, proc_lines=lambda: lines, proc_env_key=lambda _: "synthetic",
                        proc_identity=lambda *_: next(started), http_json=lambda *a, **kw: sent.append(a)):
            engine, = cli["discover_splash_engines"](info, {}, discovery)
            self.assertTrue(engine["error"])
            self.assertFalse(discovery.credentials)
            self.assertFalse(sent)

    def test_legacy_discovery_retries_missing_servers_and_refreshes_rejected_key(self):
        discovery = cli["SplashDiscovery"]()
        info = {"ok": True, "loaded": [{"id": "Test"}]}
        lines = []
        keys = iter(("old", "new"))

        def get(url, key, timeout):
            if key == "old":
                error = urllib.error.HTTPError(url, 401, "synthetic", {}, io.BytesIO())
                error.close()
                raise error
            return {"ready": True}

        with patch.dict(self.collect.__globals__, proc_lines=lambda: lines, proc_env_key=lambda _: next(keys),
                        proc_identity=lambda *_: 10, http_json=get), patch("time.monotonic", side_effect=lambda: self.now):
            self.assertFalse(cli["discover_splash_engines"](info, {}, discovery))
            lines.append((42, "server.server --serve-record demo --model omlx/Test --port 8123"))
            self.now += 15
            engine, = cli["discover_splash_engines"](info, {}, discovery)
            self.assertEqual(engine["error"], "HTTP 401")
            self.assertFalse(discovery.credentials)
            engine, = cli["discover_splash_engines"](info, {}, discovery)
            self.assertTrue(engine["status"]["ready"])

    def test_persistent_splash_failures_back_off_then_recover(self):
        info = {"ok": True, "loaded": [{"id": "Test", "external_engine": "splash"}]}

        def processes():
            scans.append(self.now)
            return [(42, "server.server --serve-record demo --model omlx/Test --port 8123")]

        def identity(pid, port):
            if blocked and code is None:
                raise ProcessLookupError()
            return 10

        def get(url, key, timeout):
            if blocked:
                error = urllib.error.HTTPError(url, code, "synthetic", {}, io.BytesIO())
                error.close()
                raise error
            return {"ready": True}

        for code in (401, 403, None):
            discovery = cli["SplashDiscovery"]()
            scans, reads, blocked = [], [], True
            with self.subTest(code=code), patch("time.monotonic", side_effect=lambda: self.now), \
                    patch.dict(self.collect.__globals__, proc_lines=processes, proc_identity=identity,
                               proc_env_key=lambda pid: reads.append(pid), http_json=get):
                for _ in range(60):
                    self.now += 1
                    engine, = cli["discover_splash_engines"](info, {}, discovery)
                    self.assertTrue(engine["error"])
                    self.assertFalse(discovery.credentials)
                self.assertEqual(len(scans), 1 if code else 7)
                self.assertEqual(len(reads), 7 if code else 0)
                blocked = False
                self.now += 15
                engine, = cli["discover_splash_engines"](info, {}, discovery)
                self.assertTrue(engine["status"]["ready"])
                self.assertFalse(discovery.retries)

    @unittest.skipUnless(sys.platform == "darwin", "Darwin libproc")
    def test_darwin_identity_requires_own_live_tcp_listener(self):
        identity = cli["proc_identity"]
        pid = os.getpid()
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as listener:
            listener.bind(("127.0.0.1", 0))
            port = listener.getsockname()[1]
            with self.assertRaises(ProcessLookupError):
                identity(pid, port)
            listener.listen(1)
            started = identity(pid, port)
            self.assertGreater(started[0], 0)
            self.assertIn(started[1], range(1_000_000))
            self.assertEqual(identity(pid, port), started)
        with self.assertRaises(ProcessLookupError):
            identity(pid, port)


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


class AdaptivePollingTests(unittest.TestCase):
    def test_json_stream_opts_in_without_changing_fixed_cli_or_single_snapshot(self):
        main = cli["main"]
        for options, expected in (([], [1, 1, 1]), (["--adaptive"], [3, 5, 1]),
                                  (["--adaptive", "--once"], [])):
            frames = iter([{"ok": True, "loaded": []}, {"ok": False, "loaded": []},
                           {"ok": True, "loaded": [{"is_loading": True}]}])
            delays = []

            def wait(seconds):
                delays.append(seconds)
                if len(delays) == 3:
                    raise StopIteration

            with self.subTest(options=options), patch.dict(main.__globals__,
                    read_omlx_config=lambda: ("", None), read_model_settings=dict,
                    collect=lambda *_: ([], next(frames))), patch("signal.signal"), \
                    patch("time.sleep", wait), patch("sys.stdout", new_callable=io.StringIO) as out, \
                    patch("sys.argv", ["omlx-live", "--watch", "--json", *options]):
                if expected:
                    with self.assertRaises(StopIteration):
                        main()
                else:
                    self.assertEqual(main(), 0)
                self.assertEqual(delays, expected)
                payloads = [json.loads(line) for line in out.getvalue().splitlines()]
                if options == ["--adaptive"]:
                    self.assertEqual([p["poll_interval"] for p in payloads], expected)
                else:
                    self.assertEqual(len(payloads), len(expected) or 1)
                    self.assertTrue(all("poll_interval" not in p for p in payloads))

    def test_idle_backoff_and_user_preference(self):
        poll = cli["poll_interval"]
        online = {"ok": True, "loaded": []}
        self.assertEqual(poll([], online, 1), 3)
        self.assertEqual(poll([], {"ok": False, "loaded": []}, 1), 5)
        online["loaded"] = [{"is_loading": True}]
        self.assertEqual(poll([], online, 1), 1)
        online["loaded"] = [{"loaded": True}]
        self.assertEqual(poll([], online, 1), 1)
        idle = [{"snap": {"ready": True}}]
        self.assertEqual(poll(idle, online, 1), 2)
        self.assertEqual(poll(idle, online, 3), 3)

    def test_one_busy_engine_keeps_all_models_live(self):
        poll = cli["poll_interval"]
        info = {"ok": True, "loaded": [{"loaded": True}, {"loaded": True}]}
        for activity in ({"ready": False}, {"active_requests": [{}]}, {"window": {"decode_tokens": 1}},
                         {"window": {"prefill_tokens": 128}}, {"scheduler": {"active": 2}},
                         {"scheduler": {"decoding": 1}}, {"scheduler": {"queued": 1}},
                         {"scheduler": {"prefilling": 1}}, {"scheduler": {"waiting_resources": 1}}):
            with self.subTest(activity=activity):
                engines = [{"snap": {"ready": True}}, {"snap": {"ready": True, **activity}}]
                for interval in (1, 2, 3):
                    self.assertEqual(poll(engines, info, interval), interval)


if __name__ == "__main__":
    unittest.main()
