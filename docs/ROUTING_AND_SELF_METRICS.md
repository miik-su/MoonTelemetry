# 条件路由与自身指标

```sh
moon run cmd/moontelemetry --target native -- validate --config examples/routing-self-metrics.json
```

[示例配置](../examples/routing-self-metrics.json)将日志脱敏并分批，按严重度分流到两个
Debug 目标。运行示例时，在 14318 端口提供独立 OTLP 接收端，或修改 `otlp/self.endpoint`。
配置校验检查结构和预算，连接由运行时建立。

## 条件路由

在 `service.pipelines.<id>.routing` 配置 `rules` 和 `default_exporters`。
每条规则包含 `exporter` 和 [过滤器表达式](FILTERING.md) `condition`。每管线允许
1–16 条规则、最多 16 个目标。规则和兜底只能引用管线挂载的目标。兜底至少一个，
每个挂载目标都要被规则或兜底引用。

Logs、Span、指标点分别在处理与 Batch 之后匹配。每条记录发往所有命中的目标，
同一目标最多一份。只有一条规则都未命中才使用兜底。一个目标可同时作为匹配目标和
兜底。每份副本保留其所属资源、作用域和指标元数据，空组随未选中的记录一起移除。
普通管线省略 `routing` 时继续整批广播。

资源属性和日志严重度按现有过滤语义解释。脱敏删除的字段无法参与匹配。
`processedRecords` 按管线记录计数，各出口的 `accepted`、`delivered` 和
`overflowDropped` 分别按目标副本计数。`routingFailedOutputs` 记录无法构建的
目标批次；失败目标不会收到原始未筛选数据。路由消耗额外工作预算。

例如，一条记录同时命中 A 的两条规则和 B 的一条规则，且只挂载 A、B。
此时 `routingSelectedCopies` 增加 2，`routingDeselectedCopies` 增加 0，
`routingDeduplicatedCopies` 增加 1。若再挂载未命中的 C，只有未选中数增加到 1。
去重统计同一目标的额外命中次数，不能计入未选中数或丢失数。

`reject_on_overload` 在入队前为所有挂载目标各预留一个槽位及原始编码包字节，
计入逻辑预算，批处理期间保留至出批。处理后体积增长仍可能导致出口溢出。
目标暂时拥堵可能拒收一条本来会发往其他目标的记录。HTTP 200 仍表示易失输入入队。

## 自身指标

省略 `service.self_metrics` 时关闭。启用时指定一个独立的 `otlp/<id>` 出口，不得
挂载到业务管线。每个同时运行的实例使用唯一且不含敏感信息的 `instance_id`，
允许 1–128 个 ASCII 字母、数字、点、下划线或连字符。默认间隔 30000 毫秒，
允许 1000–3600000 毫秒。一次发送完成后再等待下一间隔，最多一个批次在途。

发送到配置基址下的 `/v1/metrics`，支持 JSON 和 Protobuf。复用已有 HTTP 期限、
重试和全局逻辑预算。自身快照不走业务队列，也不把该出口的发送数纳入下一次快照。
请指向独立接收端，避免把指标经外部配置转发回同一实例。健康 JSON 的
`selfMetrics` 提供诊断。退出时取消周期任务及在途发送。
可选 `final_timeout_ms` 默认 0，启用时在排空结算后、关闭出口前另给 1–5000 毫秒，
尝试发送一次快照，含出口重试耗时。运行时 `selfMetrics.finalStatus` 取值为
`disabled / pending / sent / failed / timeout`。下游故障不会阻止退出，快照不保证送达。

| 前缀 | 类型 | 含义 |
| --- | --- | --- |
| `moontelemetry.receiver.*` | 累计 Sum、活动连接 Gauge | 接收请求、成功、拒绝和超时；分类沿用接收统计 |
| `moontelemetry.processor.*` | 累计 Sum | 处理、过滤与失败记录 |
| `moontelemetry.routing.failed_outputs` | 累计 Sum | 无法构建的目标批次 |
| `moontelemetry.routing.matched / fallback` | 累计 Sum | 命中规则或走兜底的记录数，每条记录只计一次 |
| `moontelemetry.routing.selected / deselected` | 累计 Sum | 选中与未选中的记录和目标组合数，未选中属于正常分流 |
| `moontelemetry.routing.deduplicated / failed_copies` | 累计 Sum | 同目标重复命中省去的副本数、构建失败的副本数，队列溢出另计 |
| `moontelemetry.exporter.retry_attempts` | 累计 Sum | 业务出口再次调用 HTTP POST 的次数，不计首次请求和未执行的退避计划，不能证明请求已到达下游 |
| `moontelemetry.exporter.failed_batches` | 累计 Sum | 业务出口最终失败批次，多个管线共享的出口只统计一次，两个计数均排除自身指标出口 |
| `moontelemetry.output.*` | 累计 Sum、保留字节 Gauge | 目标副本与队列字节，跨目标汇总 |
| `moontelemetry.memory.*`、`moontelemetry.process.rss` | Gauge | 逻辑及请求预算，平台支持时报告 RSS |

累计值随进程重启重置。资源属性固定为服务名、版本和管理员配置的实例 ID。不附带
请求、目标、管线或用户遥测的标签。名称属于项目自身，不承诺与 Go Collector 的
内部指标同名。模型按 [OTLP Metrics 数据模型](https://opentelemetry.io/docs/specs/otel/metrics/data-model/) 编码。

周期采样在排空前停止。最后一个周期的 `output.shutdown_lost` 可能为零，
最终统计请查看 [CLI 关闭事件](DATA_MODEL.md)。上述重试口径和关闭事件适用于
0.1.5 之后的源码，已发布的 0.1.5 在进入退避时计数。
