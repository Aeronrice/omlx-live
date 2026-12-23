# oMLX Live

**在 Mac 菜单栏看本地模型每秒生成多少 Token。** 点击速度或待机图标，查看等级、首字延迟、草稿接受率、缓存命中率和内存占用。关掉窗口，监控继续运行。

[下载 macOS 版](https://github.com/Aeronrice/omlx-live/releases/latest) · [English](README.en.md) · [隐私说明](PRIVACY.md) · [更新记录](CHANGELOG.md)

[![macOS CI](https://github.com/Aeronrice/omlx-live/actions/workflows/ci.yml/badge.svg)](https://github.com/Aeronrice/omlx-live/actions/workflows/ci.yml)

![oMLX Live 实时监控面板，展示模拟引擎的解码、预填充、草稿接受率和延迟](docs/monitor.png)

*界面预览由自动化测试使用合成数据生成。示例数值仅用于展示。*

## 开始使用

需要 **Apple 芯片 Mac、macOS 14 或更高版本、Python 3.9+** 和正在本机运行的 oMLX。实时指标依赖 oMLX 启动的 Splash 引擎及其状态接口。此项目是独立监控工具，界面为简体中文。应用不包含模型或推理服务。

1. 从 [v1.1.0](https://github.com/Aeronrice/omlx-live/releases/tag/v1.1.0) 下载 [macOS 安装包](https://github.com/Aeronrice/omlx-live/releases/download/v1.1.0/oMLX-Live-v1.1.0-macOS-arm64.zip) 和 [SHA256SUMS.txt](https://github.com/Aeronrice/omlx-live/releases/download/v1.1.0/SHA256SUMS.txt)，放在同一文件夹。
2. 在该文件夹运行 `shasum -a 256 -c SHA256SUMS.txt`，确认结果为 `OK`，再解压并将应用移到「应用程序」。
3. 启动 oMLX Live。加载 Splash 模型并发出请求后，菜单栏只显示解码速度。模型卸载后，点击「待机」查看上一轮的等级分布和累计用量。

> 下载包采用 ad hoc 签名，未经 Apple Developer ID 签名或公证。macOS 可能阻止打开。可在审阅源码后[本地构建](#从源码构建)。请保留系统安全设置，参阅 [Apple 的应用安全说明](https://support.apple.com/zh-cn/102445)。

## 读懂菜单栏

| 显示示例 | 含义 |
| --- | --- |
| `122 t/s` | 近 5 秒解码速度约 122 Token/s |
| `— t/s` | 暂无解码样本，点击可查看预填充进度等详情 |
| `待机` | 服务在线，等待模型加载 |
| `已加载` | 已有模型，但暂未检测到可读取的 Splash 引擎 |
| `离线` | 无法连接本机 oMLX 服务，监控会继续重试 |

- **点击菜单栏**打开小面板，右键可暂停、重连或退出。齿轮菜单支持选择 1、2、3 秒刷新间隔。
- **待机点阵图**显示上一次从加载到卸载期间所选引擎的等级触发次数。首次有效评级、等级切换和空闲后再次评级各计一次。连续相同等级只计一次。每行右侧标有准确次数，数量较大时点的刻度会自动调整。没有有效评级的轮次会保留上一次记录。
- **点击 Decode、Prefill 或 Draft** 切换 60 秒趋势图。Decode 和 Draft 在窗口样本不足时显示「累计」。
- **Prefill** 只统计近 5 秒内连续新增的输入 token 和预填充耗时。某次刷新没有有效增量时，实时速度显示「—」，曲线留空，下一次从新样本开始计算。连续新增至少 128 个 token 才参与本次评分。
- **点击等级**查看评分。Draft、Decode、Prefill、首字延迟 TTFT 分别占 20%、35%、35%、10%。缺失项不计入分母，分数是便于观察变化的启发式指标。
- **多引擎**默认优先跟随正在生成内容的引擎，也可手动固定到一个引擎。

在应用窗口按 `⌘L` 打开菜单栏小面板，`⌘P` 暂停或恢复，`⌘R` 重连，`⌘W` 关窗，`⌘Q` 退出。退出监控不影响 oMLX 服务。

![使用合成数据展示待机小面板和监控窗口中的上轮等级触发次数](docs/standby.png)

## 从源码构建

安装 Xcode 16 或更新版本并选择 Swift 6 工具链，在 Mac 上运行以下命令。SwiftPM 无外部包依赖，采集脚本只依赖 Python 标准库。

```sh
git clone https://github.com/Aeronrice/omlx-live.git
cd omlx-live
git switch --detach v1.1.0
python3 -I -B Tests/test_collector.py
swift test
./script/build_and_run.sh --verify
```

构建脚本会启动 `dist/oMLX Live.app`。仅打包时运行 `./script/build_and_run.sh --package`，签名并校验后的 ZIP 与校验文件位于 `outputs/v1.1.0/`。

### 终端模式

```sh
python3 -I -B Resources/omlx-live
python3 -I -B Resources/omlx-live --json --once
```

第二条命令的输出可能包含本地模型名、请求 ID、进程号及使用情况，请勿直接附到公开 Issue。

## 数据和排障

- 本机的服务配置、模型配置和历史统计来自 `~/.omlx/`。采集器使用当前用户的进程信息发现 Splash，状态请求仅发往回环地址。没有云端账户、远程遥测或自动上传。详见[数据流说明](PRIVACY.md)。
- 一直显示离线时，请检查 oMLX 是否允许通过本机回环地址连接。端口或认证信息变动后按 `⌘R`。如果只有累计统计，请确认模型使用了兼容的 Splash 引擎。
- 报告问题前请先阅读[贡献指南](CONTRIBUTING.md)和[安全说明](SECURITY.md)。

[MIT 许可](LICENSE) · 本项目独立于 oMLX 和 Splash。
