# Changelog

## [1.1.3](https://github.com/Aeronrice/omlx-live/releases/tag/v1.1.3) (2026-12-26)

### Changed

- Reuse discovery results for healthy Splash engines. Verify the same user's process start time and local listener before reusing its in-memory key. Rediscover changed processes and back off on repeated failures.
- Create the menu panel on demand and release its SwiftUI content on close. Keep the selected metric, and skip measuring unchanged menu titles.
- Keep the selected refresh rate during loading, queued work and inference. Slow down idle polling and update the window clock independently of unchanged standby content. The CLI retains its fixed interval unless adaptive JSON streaming is requested.

[Compare changes since 1.1.2](https://github.com/Aeronrice/omlx-live/compare/v1.1.2...v1.1.3)

## [1.1.2](https://github.com/Aeronrice/omlx-live/releases/tag/v1.1.2) (2026-12-26)

### Fixed

- After a gap in native activity or model status, the first valid prefill counter establishes a new baseline. A stale speed can no longer reappear in the grade.
- Match oMLX-staged Splash IDs even when different names normalize to the same text. A bad Splash response affects only that engine.
- Keep a pinned model and its recent chart history through temporary outages. Draw a gap for missing samples and clear the pin after a confirmed unload.
- Refresh overdue session stats first within the two-second polling budget. Grade thresholds now use the displayed one-decimal score.

### Changed

- Skip process scans on confirmed idle and native-only polls. Reuse Splash launch details until the model list changes, a connection fails or the discovery cache expires.
- Keep only timestamps and counters for the Splash sampling window. The app skips terminal-only trend data.
- Share grading rules between the collector, grade details and standby chart. The panel and window share their rate cards and graphs.

[Compare changes since 1.1.1](https://github.com/Aeronrice/omlx-live/compare/v1.1.1...v1.1.2)

## [1.1.1](https://github.com/Aeronrice/omlx-live/releases/tag/v1.1.1) (2026-12-25)

### Added

- Native oMLX Runtime monitoring in the menu panel, window and CLI. View loading time, context and output limits, memory, live request speeds, queues and per-model session totals.
- Runtime labels and separate histories for models sharing the same oMLX port. Splash keeps its own draft and latency metrics.

### Changed

- Only current activity contributes to native speed graphs and grades. Session averages are labeled separately. An unchanged prefill counter drops out on the first quiet poll.

### Fixed

- The menu bar reserves the width of `999 t/s` and switches to `1.0K t/s` at 1,000 tokens per second. The unit and neighboring icons stay in place.

[Compare changes since 1.1.0](https://github.com/Aeronrice/omlx-live/compare/v1.1.0...v1.1.1)

## [1.1.0](https://github.com/Aeronrice/omlx-live/releases/tag/v1.1.0) (2026-12-23)

### Added

- The standby panel and window show a neon dot plot of grade counts from the last graded run. Only aggregate counts are saved locally.

### Changed

- The menu bar shows only decode speed during inference. The display mode picker has been removed. Click the speed to inspect grades and other metrics.

### Fixed

- Prefill now shows a gap and drops out of the live grade as soon as a poll detects no new prefill work. Each burst starts a fresh average.

[Compare changes since 1.0.0](https://github.com/Aeronrice/omlx-live/compare/v1.0.0...v1.1.0)

## [1.0.0](https://github.com/Aeronrice/omlx-live/releases/tag/v1.0.0)

First public release for Apple silicon Macs.

- Native menu bar display, compact panel and full SwiftUI dashboard.
- Five-second decode, prefill and draft metrics with 60-second history.
- Per-engine grade, request activity, latency, memory and cache statistics.
- Automatic engine selection, manual pinning, pause and reconnect.
- Local cumulative usage view and a standalone terminal collector.
- Loopback-only requests with redirects and proxies disabled.
- Ad hoc signed arm64 ZIP, SHA-256 checksum and source build instructions.
