# MoonTelemetry 0.1.7 验证

2026-12-18 发布 [Mooncakes 0.1.7](https://mooncakes.io/docs/miik-su/moontelemetry%400.1.7)。
[v0.1.7](https://github.com/miik-su/MoonTelemetry/tree/v0.1.7) 对应 `cb7ba424b88a8d5ab77b78f6d0ddeb507f491139`。
发布后使用独立 Windows Native 项目从注册表安装，下载包与发布包的 SHA-256 一致。
库版本断言、Protobuf 往返、CLI 版本、健康检查、错误凭证 401、OTLP 写入和 JSONL 投递均通过。
安装包内的准入、路由和自身指标测试通过 4/4。MSVC 编译上游 async 时出现 EINVAL
宏重复定义警告 C4005，构建成功。详见[命令、输出和校验值](consumer-install.json)。

## 发布源码 main 自动检查

关键检查 Ubuntu 116 项、Windows 114 项通过。macOS 执行 Native 冒烟，手动全量任务跳过。

- [Official Collector interoperability](https://github.com/miik-su/MoonTelemetry/actions/runs/50095371994) · success
- [Coverage guided mutation regression](https://github.com/miik-su/MoonTelemetry/actions/runs/50095373471) · success
- [Separate Collector mixed-signal checks](https://github.com/miik-su/MoonTelemetry/actions/runs/50095372081) · success
- [macOS Native and optional full suite](https://github.com/miik-su/MoonTelemetry/actions/runs/50095372377) · success
- [Native lifecycle fault checks](https://github.com/miik-su/MoonTelemetry/actions/runs/50095372027) · success
- [Linux Compose and TLS deployment checks](https://github.com/miik-su/MoonTelemetry/actions/runs/50095371968) · success
- [Native key checks](https://github.com/miik-su/MoonTelemetry/actions/runs/50095371960) · success
- [Bounded Native load matrix](https://github.com/miik-su/MoonTelemetry/actions/runs/50095372049) · success

## 复杂 Metrics 专项

Windows x64、MSVC、moonc 1.0.0-rc1，仓库根目录执行
`moon run benchmarks/metrics --target native --release`。[原始输出](metrics.txt)
来自一次本机运行，JSON 为 7,710 点/秒，Protobuf 为 8,841 点/秒。
每次解码 100 份[五类指标样本](../../../tests/fixtures/expanded/metrics.json)，
覆盖 Gauge、Sum、Histogram、ExponentialHistogram 和 Summary。
每轮校验命中 100 点、兜底 400 点、去重 100 份、失败 0 份，再汇总 20 轮。
计时包含解码、条件路由和两个目标的重新编码，不含样本构造、网络或落盘。
单次结果受机器负载影响，不能据此推断版本提速或部署容量。

## 关键回归

- [准入与回滚](../../../tests/integration/reservation_test.mbt)覆盖出口争用和预算释放。
- [路由](../../../tests/integration/routing_test.mbt)核对严格模式下脱敏、分批、匹配、兜底、去重和副本选择。
- [自身指标](../../../tests/integration/self_metrics_test.mbt)覆盖定时导出、默认关闭最终采样、停机发送和下游超时。

本轮未手动执行全量套件，未重跑 24 小时长测。
