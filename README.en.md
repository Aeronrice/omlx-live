# oMLX Live

A native macOS menu bar monitor for local oMLX and Splash inference. See generation speed without switching windows, then click the speed for a 60-second history, latency, cache and memory metrics. The interface is in Simplified Chinese.

[Download](https://github.com/Aeronrice/omlx-live/releases/latest) · [简体中文](README.md) · [Privacy](PRIVACY.md) · [MIT](LICENSE)

![Live monitor with synthetic decode, prefill, draft and latency data](docs/monitor.png)

*The preview uses synthetic data from the rendering test. It does not represent a benchmark.*

## Install

Use an Apple silicon Mac running macOS 14 or later with Python 3.9+ and oMLX installed locally. Live metrics require an oMLX-managed Splash engine with a compatible status endpoint. Models and inference servers are separate.

1. Download the [arm64 ZIP](https://github.com/Aeronrice/omlx-live/releases/download/v1.1.0/oMLX-Live-v1.1.0-macOS-arm64.zip) and [SHA256SUMS.txt](https://github.com/Aeronrice/omlx-live/releases/download/v1.1.0/SHA256SUMS.txt) from [v1.1.0](https://github.com/Aeronrice/omlx-live/releases/tag/v1.1.0).
2. Run `shasum -a 256 -c SHA256SUMS.txt` in the download directory. If it reports `OK`, unzip the app and move it to Applications.
3. Start oMLX Live. Load a Splash model in oMLX and run a request. The menu bar shows only decode speed, with `— t/s` until a sample is available. Click for the grade and other details.

The binary has an ad hoc signature. It has no Developer ID signature or Apple notarization, so Gatekeeper may block it. You can review and build the source with Xcode 16+ and Swift 6. See [Apple's guidance](https://support.apple.com/en-us/102445).

```sh
git clone https://github.com/Aeronrice/omlx-live.git
cd omlx-live
git switch --detach v1.1.0
python3 -I -B Tests/test_collector.py
swift test
./script/build_and_run.sh --verify
```

The script launches `dist/oMLX Live.app`. For the standalone terminal monitor, run `python3 -I -B Resources/omlx-live`.

## Controls

- Click the speed or standby icon for a quick view. Use the gear to select the polling interval. Right-click to pause, reconnect or quit.
- Once all models unload, the standby dot plot shows counts from the last graded run. The first valid grade, each grade change and a return to activity after idle each count once. Repeated readings of the same grade count once. The plot adjusts its scale and lists exact counts on the right.
- Select Decode, Prefill or Draft to switch graphs. Decode and Draft fall back to cumulative figures (累计) when the five-second window lacks samples.
- Prefill counts consecutive increases in both input tokens and prefill time over the last five seconds. A poll without progress shows a dash and leaves a gap in the graph. The next burst starts fresh and contributes to the grade once it reaches 128 tokens in the window.
- Click the grade for its components. Draft acceptance and length contribute 20%, decode and prefill 35% each, and median time to first token 10%. The heuristic reweights available metrics when some are missing.
- Close the window to continue in the menu bar. Use ⌘L for the panel, ⌘P to pause, ⌘R to reconnect and ⌘Q to quit.

![Standby grade counts in the menu panel and dashboard using synthetic data](docs/standby.png)

Only local loopback endpoints are supported. The bundled collector inspects local oMLX settings and same-user process information to discover and authenticate to Splash. Review [the data flow](PRIVACY.md) before sharing logs or screenshots. This is an independent project.
