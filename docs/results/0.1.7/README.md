# MoonTelemetry 0.1.7 验证

## 复杂 Metrics 专项

Windows x64、MSVC、moonc 1.0.0-rc1，仓库根目录执行
`moon run benchmarks/metrics --target native --release`。[原始输出](metrics.jsonl)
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
