# 八月黑客松验收证据索引

项目署名、GitHub 仓库所有者和 Mooncakes 命名空间均为 `miik-su`。
截至 `b18a741` 的 194 条提交原署名为 `たのしい`，GitHub 显示关联账号 `mik1e80`。
项目通过根目录 `.mailmap` 将该历史署名归入 `miik-su`，可用
`git shortlog -sn b18a741` 复核。原始提交、哈希和标签保持不变。
此映射用于项目署名统计，不能单独证明两个账号的持有人身份。

原始核对日期：2026-11-27。适用活动为 2026 MoonBit 国产基础软件生态开源大赛
「8 月黑客松」，依据[活动说明](https://bxup9uklfcb.feishu.cn/wiki/KNrVwEVFziPHiGkQtwhc6w3gndd)第三、六、八、九节。
本文汇总公开仓库证据，申报承诺和资格以参赛者实际提交的材料与活动方通知为准。

## 0.1.10 验收候选

- 基于 main `fc224d2fc941ef84df8496e1206543915aeaceb0`，保留其 RC3 工具链、双接收器三信号路由和最终自指标验证，并整合出口文件隔离、安全 CLI 诊断和已解析响应元数据上限。
- 使用 `moon version --all` 核验 moonc ≥ 1.0.0-rc3；仓库的 [SDK/Core 锁](../.github/actions/setup-verified-moon/lock.json) 固定 RC3 编译器及归档哈希。[README](../README.md) 描述安装与示例，[范围](../SCOPE.md) 明确安全及功能边界。
- 验收可执行 `moon check --target native --deny-warn`、`moon build cmd/moontelemetry --target native --release --deny-warn`、`moon test --target native --deny-warn`、`moon run examples/codec-demo --target native` 和 `moon run tools/check_distribution.mbtx --target native`。公开 CI 的逐包、整仓、故障与互操作测试分别核对实际提交。
- 项目采用 Apache-2.0，来源与依赖许可见 [第三方声明](../THIRD_PARTY_NOTICES.md)，[依赖验证](../tools/check_dependencies.mbtx) 核对完整包清单、许可来源。正式发布状态以 [Mooncakes](https://mooncakes.io/docs/miik-su/moontelemetry) 和独立安装结果为准；不得把旧包或其他提交的 CI 当作当前验证。
- 现有 0.1.9 发布与历史测试证据仍保持原始版本身份；不得改写旧标签或推断验收结果。

## 0.1.9 维护记录

[HTTP 与安全验证](results/0.1.9/README.md)仅对应本次维护，不回溯改变申报基线或历史长测。

## 0.1.8 维护记录

[验证与依赖来源](results/0.1.8/README.md)覆盖强制关停清理、署名及 protobuf 来源。历史验收基线和长测版本保持不变。

## 0.1.7 维护记录

[发布、自动检查与独立安装](results/0.1.7/README.md)覆盖严格准入、鉴权顺序、路由统计、停机指标与复杂 Metrics。历史长测仍对应 0.1.5。

## 0.1.6 维护记录

[发布与独立安装验证](results/0.1.6/README.md)记录停机排空修复及 main 自动检查。下方申报基线与长测版本保持不变。

## 0.1.5 六项承诺复核

[Mooncakes 0.1.5](https://mooncakes.io/docs/miik-su/moontelemetry%400.1.5) 于 2026-12-16 发布。
[独立安装及 Collector 运行记录](results/0.1.5/consumer-install.json)与[24 小时合成负载原始数据](results/0.1.5/mixed-86400.raw.json)均对应以下源码。

本节对照更新后的申报书，以 [67119c5](https://github.com/miik-su/MoonTelemetry/tree/67119c51d3d2e0d792f4a331c0ba05f2d85d3f57) 为源码基线。
这是赛后维护记录，不改变早期仓库快照。各平台与版本见 [0.1.5 验证记录](results/0.1.5/README.md)。

| 项目 | 核对内容与证据 |
| --- | --- |
| 1. 统一接收 | [三信号与 gzip](../tests/integration/collector_test.mbt)、[JSON 与 Protobuf 互操作](https://github.com/miik-su/MoonTelemetry/actions/runs/48929100123)、[复杂度限制](../core/data/complexity_test.mbt) |
| 2. 模块化 Pipeline | [多目标隔离](../tests/integration/isolation_test.mbt)、[路由去重与兜底](../tests/integration/routing_test.mbt)、[两种接收策略](../tests/integration/delivery_policy_test.mbt) |
| 3. 数据处理 | [属性转换](../processor/transform_test.mbt)、[过滤与脱敏次序](../tests/integration/filter_pipeline_test.mbt)、[批处理](../service/runtime_test.mbt)、[自定义处理器](../core/component/plugin_api_test.mbt) |
| 4. 多目标导出 | [文件轮转及权限](../tests/integration/exporter_safety_test.mbt)、[重试与期限](../tests/integration/export_deadline_test.mbt)、[三信号双目标实测](results/0.1.5/mixed-5.raw.json) |
| 5. 资源与安全 | [动态预算](../tests/integration/dynamic_budget_test.mbt)、[隐私配置](../tests/integration/delivery_policy_test.mbt)、[访问控制](../tests/integration/access_control_test.mbt)。自 [c6ba82f](https://github.com/miik-su/MoonTelemetry/commit/c6ba82f) 起使用 accept 返回的实际对端，不能以 5929612 或 0.1.4 替代此验证。 |
| 6. 运行与观测 | [健康凭据、白名单继承与 32 连接预留场景](../tests/integration/access_control_test.mbt)、[双编码自身指标与业务重试、失败统计](../tests/integration/self_metrics_test.mbt)、[生命周期](https://github.com/miik-su/MoonTelemetry/actions/runs/48929100224)、[Windows Ctrl+Break 历史原始结果](results/2026-11-23/windows-console.raw.json) |

## 0.1.4 历史交付版本

| 项目 | 已核实事实 |
| --- | --- |
| 公开仓库 | [miik-su/MoonTelemetry](https://github.com/miik-su/MoonTelemetry)，实际默认分支 `main` |
| 正式交付 | [GitHub Release v0.1.4](https://github.com/miik-su/MoonTelemetry/releases/tag/v0.1.4)，源码 `69fdbb66904b91ed289dafed1faa1ff2a1155b88` |
| 自查基线 | `26ac7f140fa2935ea0626f5c307567e5412ec831`，2026-11-27 本地 Native 检查、四个关键包 55 项测试和编解码示例通过 |
| CI | 同一自查基线的 [Windows/Linux 关键检查](https://github.com/miik-su/MoonTelemetry/actions/runs/45811002338)、[官方 Collector 互操作](https://github.com/miik-su/MoonTelemetry/actions/runs/45811002216)、[Linux 生命周期](https://github.com/miik-su/MoonTelemetry/actions/runs/45811002310)通过 |
| 构建与分发 | [正式发布核对](RELEASE_0.1.4.md)记录源码包的解包编译。2026-11-28 Mooncakes 0.1.4 发布与[独立注册表安装](results/2026-11-28/README.md)通过。 |

截至自查基线，Git 历史有 140 个自 7 月 13 日起的非合并提交，包括实现、测试和文档工作。
核心目录下非测试、非生成的 MoonBit 源文件去除空行、独立注释后约 5,127 行，行数供参考。
提交数量和行数不用于推断报名时间或正式验收结论。

## 六项申报承诺与验收证据

本节保留首版申报书及当时的验证范围。更新版请见上方 0.1.5 复核。

依据参赛者提供的申报书副本逐项对照。副本标注的 0.1.1 源码
`b25779396a8a951c6719d68ec7688533c774adc0` 来自同一仓库，位于正式版
`v0.1.4` 的提交历史中；该旧提交的[关键 CI](https://github.com/miik-su/MoonTelemetry/actions/runs/42813337342)也可查。
以下六项在 0.1.4 均有对应实现。测试文件说明检查范围，运行结果以[正式版关键 CI](https://github.com/miik-su/MoonTelemetry/actions/runs/45807575615)
及各报告所记录的被测提交为准。

| 申报承诺 | 实现及对应测试证据 | 验收边界 |
| --- | --- | --- |
| 1. 统一遥测数据接收 | OTLP/HTTP 接收 Logs、Metrics、Traces，支持 JSON、Protobuf 和 gzip，并校验数据结构与复杂度。[三信号与 gzip 集成测试](../tests/integration/collector_test.mbt)、[协议兼容矩阵](../COMPATIBILITY.md)、[Go Collector 0.165.0 双编码互操作](https://github.com/miik-su/MoonTelemetry/actions/runs/45807575796) | Native；按已记录的 OTLP 能力范围验证 |
| 2. 模块化 Pipeline | 配置 Receiver、Processor、Exporter，按顺序处理，并通过独立目标队列转发；支持 `best_effort` 和 `reject_on_overload`。[过载策略测试](../tests/integration/delivery_policy_test.mbt)、[慢出口隔离测试](../tests/integration/isolation_test.mbt)、[队列与交付说明](OPERATIONS.md#queues-and-delivery) | 入口成功表示入队；0.1.7 [严格准入](../tests/integration/reservation_test.mbt)预留槽位和原始包字节，扩容或下游失败仍可能丢失副本 |
| 3. 数据处理组件 | 提供大小保护、Resource 与记录属性处理、条件过滤、脱敏、Batch 和自定义 Processor 接口。[属性转换测试](../processor/transform_test.mbt)、[过滤与脱敏顺序测试](../tests/integration/filter_pipeline_test.mbt)、[插件接口测试](../core/component/plugin_api_test.mbt) | 依配置次序处理，过滤和脱敏取决于启用的规则 |
| 4. 多目标数据导出 | 支持调试输出、轮转 JSONL 和 OTLP/HTTP JSON／Protobuf 转发；实现有限重试、退避、Retry-After、单次及总超时。[轮转与出口测试](../tests/integration/exporter_safety_test.mbt)、[期限与重试等待测试](../tests/integration/export_deadline_test.mbt)、[断线恢复测试](../tests/integration/exporter_recovery_test.mbt) | 各目标独立计数；有限重试和易失队列的交付语义见运行说明 |
| 5. 资源与安全保护 | 提供动态请求和共享逻辑内存预算、请求与连接边界、Bearer Token 鉴权、来源限制、属性白名单及正文遮盖；报告 Native RSS。[动态预算测试](../tests/integration/dynamic_budget_test.mbt)、[接收安全测试](../tests/integration/receiver_security_test.mbt)、[隐私配置测试](../tests/integration/delivery_policy_test.mbt)、[资源观测样本](results/2026-11-26/README.md) | 逻辑预算与实际 RSS 分开观察；管理员配置与部署信任范围见[威胁模型](THREAT_MODEL.md) |
| 6. 运行管理与可观测性 | 提供 JSON 配置验证、CLI、组件注册、存活和就绪检查、运行计数与关闭流程。[就绪测试](../tests/integration/readiness_test.mbt)、[插件集成测试](../tests/integration/plugin_test.mbt)、[生命周期及恢复验证](results/2026-11-25/README.md)、[Windows Ctrl+Break 原始结果](results/2026-11-23/windows-console.raw.json) | Linux 信号和 Windows 附加控制台有单独证据；服务管理器按实际部署验证 |

### 申报书中的当前完成标准

原申报书「测试与完成标准」下「2. 当前完成标准」第 121 行原文如下。

> 项目已实现首版核心 Collector 功能，具备可运行源码、配置示例、演示程序、自动化测试、协议说明、安全策略、许可证和测试记录。

同节第 123 行原文如下。

> 后续将继续完善复杂遥测模型互操作、全量自动化测试、持续模糊测试、最新版长期压力测试以及跨环境部署验证。

**全量自动化测试和跨环境部署验证属于后续工作，本次验收缺口清单不包含这两项。**
[八月黑客松活动说明](https://bxup9uklfcb.feishu.cn/wiki/KNrVwEVFziPHiGkQtwhc6w3gndd)第六节要求提供可运行的测试和示例、配置 CI，并能正常构建。
现有证据覆盖关键 CI、协议互操作、Linux Compose/TLS、Windows 控制台和本机持续负载。

## 其他交付证据

| 当前可展示的能力 | 证据 | 实际边界 |
| --- | --- | --- |
| 应用 SDK 到独立 Collector，再到文件或 OTLP 出口 | [快速开始](../README.md#快速开始)、[三信号集成测试](../tests/integration/collector_test.mbt) | Native；OTLP/HTTP JSON 与 Protobuf；应用 SDK 由上游提供 |
| 脱敏、过滤、条件路由与兜底 | [运行说明](ROUTING_AND_SELF_METRICS.md)、[路由测试](../tests/integration/routing_test.mbt)、[脱敏顺序测试](../tests/integration/filter_pipeline_test.mbt) | 处理与 Batch 后匹配；同一目标去重；按目标统计副本 |
| 自身指标 | [自身指标测试](../tests/integration/self_metrics_test.mbt)、[0.1.4 验证](results/2026-11-22/README.md) | 独立 OTLP/HTTP 出口；固定汇总指标与有限标签 |
| 安全与故障处理 | [安全策略](../SECURITY.md)、[接收测试](../tests/integration/receiver_security_test.mbt)、[恢复验证](results/2026-11-25/README.md)、[部署边界](DEPLOYMENT.md) | 信任管理员配置；队列易失；入口响应成功表示入队 |
| 持续运行 | [四小时报告](results/2026-11-25/README.md#四小时独立进程混合负载)、[24 小时报告与原始 JSON](results/2026-11-26/README.md) | 同机合成负载按被测源码统计；实际生产环境需另行验收 |
| 许可、来源与独立贡献 | [LICENSE](../LICENSE)、[NOTICE](../NOTICE)、[第三方声明](../THIRD_PARTY_NOTICES.md)、[生态定位](ECOSYSTEM.md)、[样本来源](../tests/fixtures/README.md) | 生成模型、依赖和测试样本分别申明；Go Collector 为架构参考与互操作对象 |

本地关键复查可按固定工具链执行：

```sh
moon version --all
moon check --target native
moon test config processor service tests/integration --target native
moon run examples/codec-demo --target native
```

## 资格和申报材料待确认

| 待核实事项 | 目前能确认的事实 | 验收时使用的材料 |
| --- | --- | --- |
| 初审与本仓库对应关系 | 参赛者此前告知已通过初审。尚未核实通知里的仓库链接、日期或申报编号。 | 私下比对原问卷和初审通知中的项目名与仓库链接。 |
| 报名时间与换仓 | 活动说明的报名截止为 2026-08-24 24:00。GitHub 显示本仓库创建于北京时间 2026-11-07，最早可见提交日期为 2026-11-08。 | 如果初审用了旧链接或补交渠道，保留来源材料，并核对活动方是否接受本仓库及其交付版本、哪些提交可计入。 |
| 参赛与贡献关系 | 仓库公开信息可追踪；参赛者此前说明未将同一作品作为 OSC2026 主赛项目提交。 | 根据实际报名记录核对申请人、仓库维护者和贡献关系；如有换仓或更换维护主体，附可核实说明。八月黑客松无需 Gitlink。 |

初审通知、联系方式和问卷回执留在私人材料。公开索引只记录经核对的非敏感结论和公开链接。
