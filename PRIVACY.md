# Privacy and local data · 隐私说明

oMLX Live runs on your Mac. It has no analytics SDK, remote crash reporter or account system. It makes local status requests while monitoring is enabled. It does not start inference or upload your data.

| Source | Purpose |
| --- | --- |
| `~/.omlx/settings.json` | Local oMLX host, port and authentication |
| `~/.omlx/model_settings.json` | Resolve the external runtime and draft model name |
| `~/.omlx/stats.json` | Display aggregated token and request counts by model |
| Same-user process list, start times and listening sockets | Find oMLX-managed Splash engines, verify their local listeners and detect restarts |
| Matching Splash process environment | Read the local API key used for status requests |
| oMLX `/v1/models/status` and Splash `/status` | Read model parameters, engine state and Splash performance |
| oMLX `/admin/api/activity` and `/admin/api/stats` | Read native request progress and session counters. The stats query includes the local model ID and session scope. |

Native prefill request IDs are used in memory to detect progress. The native collector omits these IDs, model paths and request contents from its JSON. It only reads status endpoints with the existing local credentials.

The collector caches a Splash key only in process memory. Before reuse it verifies the user, process ID, start time and listening port. It discards the cached key when the engine disappears, its identity changes, authentication fails or the collector exits.

The app runs its own bundled Python collector. The collector reads process information in memory and may see other command arguments or environment values. It selects the fields required for monitoring. It does not save raw process listings or include credentials in its output. Authentication is sent to the local service via HTTP headers. Proxy forwarding and HTTP redirects are disabled. Requests are restricted to the IPv4 and IPv6 loopback addresses. Use trusted local services and a trusted Python installation.

The monitor keeps recent chart samples in memory for up to 60 seconds of sampling. macOS stores the polling interval, window placement and aggregate grade counts for the last graded run. Saved grade counts contain no model names, request IDs or timestamps. Local system logs may record window and panel state changes. Exiting stops collection. Existing oMLX statistics belong to oMLX and are not removed. The CLI output and visible interface can contain model names, usage figures, process identifiers and request metadata. Do not upload them without redaction.

## 中文说明

采集在 Mac 本机进行。没有云端账户、分析 SDK、自动上传或远程崩溃报告。监控不会启动推理，也不会修改 oMLX 配置。

- 内置脚本读取 oMLX 的本机设置、模型配置和累计用量。它会检查当前用户的进程命令行，读取匹配的 Splash 进程环境以取得本机认证信息。处理时可能接触其他参数或环境值，原始列表不会写入文件。
- Splash 密钥仅缓存在采集器进程内存中。复用前检查所属用户、进程号、启动时间和监听端口。引擎消失、身份变化、认证失败或采集器退出时丢弃缓存。
- 原生监控只读本机 oMLX 的模型状态和请求活动，并在本机会话统计查询中传入模型 ID。预填充请求标识仅在内存中用于判断进度，原生监控的 JSON 不包含请求标识、模型路径或请求内容。
- 状态请求仅允许回环地址，关闭代理转发和 HTTP 重定向。密钥用于本地请求头，不输出到界面、日志或 JSON。请使用可信的本机服务和 Python 环境。
- 趋势记录保留在内存中，时间范围为最近 60 秒。系统在本机保存刷新间隔、窗口位置和上一轮有评级的各等级触发次数。等级记录不含模型名、请求标识或时间戳。系统日志仅记录窗口或面板状态。退出后停止采集，不删除 oMLX 原本保存的统计数据。
- 模型名、用量、端口、进程号和请求标识可能出现在窗口或命令行输出。录屏或提交问题前请先遮挡。本项目的预览图来自合成数据。
