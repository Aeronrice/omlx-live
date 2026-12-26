# oMLX Live

A native macOS menu bar monitor for local oMLX and Splash inference. See generation speed without switching windows, then click the speed for a 60-second history, latency, cache and memory metrics. The interface is in Simplified Chinese.

[Download](https://github.com/Aeronrice/omlx-live/releases/latest) · [简体中文](README.md) · [Privacy](PRIVACY.md) · [MIT](LICENSE)

![Native oMLX request progress, live rates and per-model session totals](docs/native.png)

*The preview uses synthetic data from the rendering test. It does not represent a benchmark.*

## Install

Use an Apple silicon Mac running macOS 14 or later with Python 3.9+ and oMLX installed locally. Version 1.1.3 supports both the native oMLX Runtime and oMLX-managed Splash engines. Models and inference servers are separate.

1. Download the [arm64 ZIP](https://github.com/Aeronrice/omlx-live/releases/download/v1.1.3/oMLX-Live-v1.1.3-macOS-arm64.zip) and [SHA256SUMS.txt](https://github.com/Aeronrice/omlx-live/releases/download/v1.1.3/SHA256SUMS.txt) from [v1.1.3](https://github.com/Aeronrice/omlx-live/releases/tag/v1.1.3).
2. Run `shasum -a 256 -c SHA256SUMS.txt` in the download directory. If it reports `OK`, unzip the app and move it to Applications.
3. Start oMLX Live. Load a model in oMLX and run a request. The menu bar shows only decode speed, with `— t/s` until a sample is available. Click for the grade and other details.

The binary has an ad hoc signature. It has no Developer ID signature or Apple notarization, so Gatekeeper may block it. You can review and build the source with Xcode 16+ and Swift 6. See [Apple's guidance](https://support.apple.com/en-us/102445).

```sh
git clone https://github.com/Aeronrice/omlx-live.git
cd omlx-live
git switch --detach v1.1.3
python3 -I -B Tests/test_collector.py
swift test
./script/build_and_run.sh --verify
```

The script launches `dist/oMLX Live.app`. For the standalone terminal monitor, run `python3 -I -B Resources/omlx-live`.

## Controls

- Click the speed or standby icon for a quick view. Use the gear to select the polling interval. Right-click to pause, reconnect or quit.
- The app uses the selected interval when it detects loading, queued work or inference. The minimum interval is two seconds for idle models, three with no model and five while offline. The footer shows the effective interval. The CLI keeps a fixed cadence unless you use `--watch --json --adaptive`.
- At 1,000 tokens per second, the menu bar switches to `1.0K t/s`. It keeps the width of `999 t/s` so nearby icons stay in place.
- Once all models unload, the standby dot plot shows counts from the last graded run. The first valid grade, each grade change and a return to activity after idle each count once. Repeated readings of the same grade count once. The plot adjusts its scale and lists exact counts on the right.
- Native oMLX sums the live decode and prefill rates of concurrent requests for the selected model. Session averages and cache hits cover completed requests since the service started. They refresh about every five seconds and stay out of the live grade. Short requests between polls may appear only in session totals.
- The native monitor uses model status, activity and per-model stats, checked against oMLX 0.8.9. If dashboard access is restricted, available model information stays visible and missing values appear as dashes.
- Select Decode, Prefill or, on Splash, Draft to switch graphs. Splash uses a five-second sampling window and labels fallback cumulative figures for Decode and Draft.
- A poll without prefill progress shows a dash and leaves a gap in the graph. After an interruption, the first native counter sets a new baseline. The next burst contributes to the grade once it reaches 128 new tokens in five seconds.
- Pin a model to keep it selected through temporary outages. The graph retains the last 60 seconds and leaves gaps for missing samples. Automatic selection resumes after a confirmed unload.
- The grade and standby chart use the displayed one-decimal score. For example, 88.0 points earns S+.
- Click the grade for its components. Native oMLX weights decode and prefill equally. On Splash, draft acceptance and length contribute 20%, decode and prefill 35% each, and median time to first token 10%. The score reweights available metrics when some are missing.
- Close the window to continue in the menu bar. Use ⌘L for the panel, ⌘P to pause, ⌘R to reconnect and ⌘Q to quit.

![Splash monitor with synthetic decode, prefill, draft and latency data](docs/monitor.png)

![Standby grade counts in the menu panel and dashboard using synthetic data](docs/standby.png)

Only local loopback endpoints are supported. The bundled collector inspects local oMLX settings and same-user process information to discover and authenticate to Splash. Review [the data flow](PRIVACY.md) before sharing logs or screenshots. This is an independent project.
