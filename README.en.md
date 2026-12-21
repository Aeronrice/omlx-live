# oMLX Live

A native macOS menu bar monitor for local oMLX and Splash inference. See generation speed without switching windows, then click the waveform for a 60-second history, latency, cache and memory metrics. The interface is in Simplified Chinese.

[Download](https://github.com/Aeronrice/omlx-live/releases/latest) · [简体中文](README.md) · [Privacy](PRIVACY.md) · [MIT](LICENSE)

![Live monitor with synthetic decode, prefill, draft and latency data](docs/monitor.png)

*The preview uses synthetic data from the rendering test. It does not represent a benchmark.*

## Install

Use an Apple silicon Mac running macOS 14 or later with Python 3.9+ and oMLX installed locally. Live metrics require an oMLX-managed Splash engine with a compatible status endpoint. Models and inference servers are separate.

1. Download the arm64 ZIP and `SHA256SUMS.txt` from the [release page](https://github.com/Aeronrice/omlx-live/releases/latest).
2. Run `shasum -a 256 -c SHA256SUMS.txt` in the download directory. If it reports `OK`, unzip the app and move it to Applications.
3. Start oMLX Live. Load a Splash model in oMLX and run a request. The menu bar shows the grade and decode speed. A `P` prefix indicates prefill.

The binary has an ad hoc signature. It has no Developer ID signature or Apple notarization, so Gatekeeper may block it. You can review and build the source with Xcode 16+ and Swift 6. See [Apple's guidance](https://support.apple.com/en-us/102445).

```sh
git clone https://github.com/Aeronrice/omlx-live.git
cd omlx-live
git switch --detach v1.0.0
python3 -I -B Tests/test_collector.py
swift test
./script/build_and_run.sh --verify
```

The script launches `dist/oMLX Live.app`. For the standalone terminal monitor, run `python3 -I -B Resources/omlx-live`.

## Controls

- Click the waveform for a quick view. The gear selects the displayed metric and the polling interval. Right-click the waveform for pause, reconnect or quit.
- Select Decode, Prefill or Draft to switch graphs. Rates use a five-second window. Cards marked 累计 show cumulative figures when recent samples are unavailable. Gaps in the graph indicate missing samples.
- Click the grade for its components. Draft acceptance and length contribute 20%, decode and prefill 35% each, and median time to first token 10%. The heuristic reweights available metrics when some are missing.
- Close the window to continue in the menu bar. Use ⌘L for the panel, ⌘P to pause, ⌘R to reconnect and ⌘Q to quit.

Only local loopback endpoints are supported. The bundled collector inspects local oMLX settings and same-user process information to discover and authenticate to Splash. Review [the data flow](PRIVACY.md) before sharing logs or screenshots. This is an independent project.
