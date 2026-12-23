# Changelog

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
