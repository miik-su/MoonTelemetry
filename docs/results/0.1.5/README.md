# 0.1.5 验证记录

被测源码为 [67119c51d3d2e0d792f4a331c0ba05f2d85d3f57](https://github.com/miik-su/MoonTelemetry/tree/67119c51d3d2e0d792f4a331c0ba05f2d85d3f57)，
Native 工具链为 `moonc 1.0.0-rc1+3c0520448`。结果文件在测量后单独提交。

## 关键路径

- [Windows 和 Ubuntu 关键检查](https://github.com/miik-su/MoonTelemetry/actions/runs/48929100119)
  覆盖 CLI、协议、接收、路由、导出、健康检查和短负载。
- [双编码自身指标](../../../tests/integration/self_metrics_test.mbt)向共享业务出口发送一批日志。
  两次 503 对应一次重试、一次最终失败。另一次自身指标发送收到 400，两项业务累计值仍各为 1。
- [外部互操作](https://github.com/miik-su/MoonTelemetry/actions/runs/48929100123)、
  [生命周期](https://github.com/miik-su/MoonTelemetry/actions/runs/48929100224)、
  [变异回归](https://github.com/miik-su/MoonTelemetry/actions/runs/48929100112)分别验证对应路径。
- [Docker/Nginx 与 TLS](https://github.com/miik-su/MoonTelemetry/actions/runs/48929028939)
  在业务代码提交 `d1597a0` 通过。后续版本号和文档变更未触发该工作流。
- [打包检查](distribution.json)验证模块与 CLI 版本、授权文件及归档路径。
  本地预检归档的摘要仅对应当次打包。

## 独立进程混合负载

Windows x64，三个回环客户端分别发送 Logs、Metrics 和 Traces，每次请求后暂停 25 毫秒。
两个独立 OTLP/HTTP 目标分别核对接收计数。数量按日志、指标点和 Span 统计。

| 时长 | 请求 | 接收记录 | 目标一 | 目标二 | 拒绝 | 传输或响应错误 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| [5 秒](mixed-5.raw.json) | 477 | 1,908 | 1,908 | 1,908 | 0 | 0 |
| [24 小时](mixed-86400.raw.json) | 8,314,855 | 33,259,277 | 33,259,277 | 33,259,277 | 0 | 0 |

北京时间 2026-12-14 20:32 至 12-15 20:32，独立进程连续负载 86,400,000 毫秒。
两次关机中断的尝试未纳入统计。日志 11,086,288 条、指标点 13,857,850 个、Span
8,315,139 个，两个接收端逐信号计数均一致，出口守恒检查通过，进程退出码为 0。
共 17,252 个采样点，时间严格递增，最大间隔 5,030 毫秒，末次采样距结束 3,797 毫秒。
Collector RSS 采样峰值 13,135,872 字节，仅代表采样点。
原始 JSON SHA-256 为 `17cfa3493c9944782860518c585f00b7e849179fa6f061520480dfc8945327e1`。

[负载工具](../../../tools/check_mixed_process.mbtx)读取 `MOONTELEMETRY_MIXED_SECONDS` 和
`MOONTELEMETRY_MIXED_PAUSE_MS`。先执行 `moon build cmd/moontelemetry --target native --release`，
再执行 `moon run tools/check_mixed_process.mbtx --target native`。仅代表本机合成环境。
