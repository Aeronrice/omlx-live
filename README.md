# oMLX Live

**在 Mac 菜单栏看本地模型每秒生成多少 Token。** 点击速度或待机图标，查看运行时、等级、预填充、缓存和内存。关掉窗口，监控继续运行。

[下载 macOS 版](https://github.com/Aeronrice/omlx-live/releases/latest) · [English](README.en.md) · [隐私说明](PRIVACY.md) · [更新记录](CHANGELOG.md)

[![macOS CI](https://github.com/Aeronrice/omlx-live/actions/workflows/ci.yml/badge.svg)](https://github.com/Aeronrice/omlx-live/actions/workflows/ci.yml)

![原生 oMLX Runtime 的请求进度、实时速度和会话统计](docs/native.png)

*界面预览由自动化测试使用合成数据生成。示例数值仅用于展示。*

## 开始使用

需要 **Apple 芯片 Mac、macOS 14 或更高版本、Python 3.9+** 和正在本机运行的 oMLX。应用不包含模型或推理服务。1.1.3 支持原生 oMLX Runtime 和由 oMLX 启动的 Splash 引擎。

1. 从 [v1.1.3](https://github.com/Aeronrice/omlx-live/releases/tag/v1.1.3) 下载 [macOS 安装包](https://github.com/Aeronrice/omlx-live/releases/download/v1.1.3/oMLX-Live-v1.1.3-macOS-arm64.zip) 和 [SHA256SUMS.txt](https://github.com/Aeronrice/omlx-live/releases/download/v1.1.3/SHA256SUMS.txt)，放在同一文件夹。
2. 在该文件夹运行 `shasum -a 256 -c SHA256SUMS.txt`，确认结果为 `OK`，再解压并将应用移到「应用程序」。
3. 启动 oMLX Live。在 oMLX 加载模型并发出请求后，菜单栏只显示解码速度。模型卸载后，点击「待机」查看上一轮的等级分布和累计用量。

> 下载包采用 ad hoc 签名，未经 Apple Developer ID 签名或公证。macOS 可能阻止打开。可在审阅源码后[本地构建](#从源码构建)。请保留系统安全设置，参阅 [Apple 的应用安全说明](https://support.apple.com/zh-cn/102445)。

## 读懂菜单栏

| 显示示例 | 含义 |
| --- | --- |
| `122 t/s` | 所选模型的解码速度约 122 Token/s |
| `1.0K t/s` | 达到 1,000 Token/s 后用 K 表示千位，菜单栏仍按 `999 t/s` 的宽度显示 |
| `— t/s` | 暂无解码样本，点击可查看预填充进度等详情 |
| `待机` | 服务在线，等待模型加载 |
| `加载中` | 正在加载原生模型，点击可查看 oMLX 提供的耗时和估算大小 |
| `已加载` | 已有模型，暂未检测到可读取的引擎 |
| `离线` | 无法连接本机 oMLX 服务，监控会继续重试 |

- **点击菜单栏**打开小面板，右键可暂停、重连或退出。齿轮菜单支持选择 1、2、3 秒刷新间隔。
- **刷新间隔**会随运行状态调整。检测到加载、排队或推理后，App 按所选间隔刷新。模型空闲、无模型待机和服务离线时，采样间隔分别至少为 2、3、5 秒。窗口底部显示实际间隔。CLI 仍按固定间隔运行，可用 `--watch --json --adaptive` 启用相同策略。
- **待机点阵图**显示上一次从加载到卸载期间所选引擎的等级触发次数。首次有效评级、等级切换和空闲后再次评级各计一次。连续相同等级只计一次。每行右侧标有准确次数，数量较大时点的刻度会自动调整。没有有效评级的轮次会保留上一次记录。
- **原生 oMLX Runtime** 按模型汇总进行中请求的 Decode 和 Prefill 速度。点击卡片切换 60 秒趋势。会话均速和缓存命中率来自本次服务启动后该模型已完成的请求，约每 5 秒更新，不参与实时评级。两次刷新之间完成的短请求可能只反映在会话统计中。
- **Splash** 使用引擎的 5 秒采样窗口，可切换 Decode、Prefill 和 Draft 三张卡片。窗口样本不足时 Decode 和 Draft 卡片会标明「累计」。
- **Prefill** 在本次刷新没有有效进度时显示「—」，曲线留空。原生运行时的采集中断后，首次恢复的计数用作新起点。近 5 秒内连续新增至少 128 个 Token 才参与本次评分。
- **点击等级**查看评分。原生 oMLX 的 Decode 和 Prefill 各占 50%。Splash 的 Draft、Decode、Prefill 和首字延迟 TTFT 分别占 20%、35%、35%、10%。缺失项不计入分母，其余权重按比例调整。
- **多引擎**默认优先跟随正在生成内容的引擎，也可手动固定到一个引擎。短暂断线时保留固定选择和最近 60 秒的趋势，缺失处留空。确认模型卸载后恢复自动跟随。
- **等级与分数**按界面显示的一位小数判断。例如 88.0 分对应 S+，待机点阵图按同一等级统计。

![Splash 运行时的解码、预填充、草稿接受率和延迟，使用合成数据](docs/monitor.png)

在应用窗口按 `⌘L` 打开菜单栏小面板，`⌘P` 暂停或恢复，`⌘R` 重连，`⌘W` 关窗，`⌘Q` 退出。退出监控不影响 oMLX 服务。

![使用合成数据展示待机小面板和监控窗口中的上轮等级触发次数](docs/standby.png)

## 从源码构建

安装 Xcode 16 或更新版本并选择 Swift 6 工具链，在 Mac 上运行以下命令。SwiftPM 无外部包依赖，采集脚本只依赖 Python 标准库。

```sh
git clone https://github.com/Aeronrice/omlx-live.git
cd omlx-live
git switch --detach v1.1.3
python3 -I -B Tests/test_collector.py
swift test
./script/build_and_run.sh --verify
```

构建脚本会启动 `dist/oMLX Live.app`。仅打包时运行 `./script/build_and_run.sh --package`，签名并校验后的 ZIP 与校验文件位于 `outputs/v1.1.3/`。

### 终端模式

```sh
python3 -I -B Resources/omlx-live
python3 -I -B Resources/omlx-live --json --once
```

第二条命令的输出可能包含本地模型名、请求 ID、进程号及使用情况，请勿直接附到公开 Issue。

## 数据和排障

- 本机的服务配置、模型配置和历史统计来自 `~/.omlx/`。确认待机或仅加载原生模型时，采集器跳过进程扫描。发现 Splash 时使用当前用户的进程信息，状态请求仅发往回环地址。没有云端账户、远程遥测或自动上传。详见[数据流说明](PRIVACY.md)。
- 一直显示离线时，请检查 oMLX 是否允许通过本机回环地址连接。端口或认证信息变动后按 `⌘R`。原生监控使用 oMLX 的模型状态、活动和分模型会话接口，已在 oMLX 0.8.9 上核对。管理接口不可用时，仍显示可读取的模型参数，缺失值显示「—」。
- 报告问题前请先阅读[贡献指南](CONTRIBUTING.md)和[安全说明](SECURITY.md)。

[MIT 许可](LICENSE) · 本项目独立于 oMLX 和 Splash。
