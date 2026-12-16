# MoonTelemetry 0.1.6 发布验证

2026-12-16 发布 [Mooncakes 0.1.6](https://mooncakes.io/docs/miik-su/moontelemetry%400.1.6)。
[v0.1.6](https://github.com/miik-su/MoonTelemetry/tree/v0.1.6) 对应干净源码
`9d32deff35e11d70e546a0cef4174afc786b4401`。发布后单独提交本页与[独立安装记录](consumer-install.json)。

## main 自动验证

| 提交 | 已通过的工作流 | Linux SIGTERM 实测 |
| --- | --- | --- |
| 合并整改 f717ae6 | [Native](https://github.com/miik-su/MoonTelemetry/actions/runs/49801173792)、[生命周期](https://github.com/miik-su/MoonTelemetry/actions/runs/49801173784)、[Docker 与 TLS](https://github.com/miik-su/MoonTelemetry/actions/runs/49801173855)、[双平台短负载](https://github.com/miik-su/MoonTelemetry/actions/runs/49801173791)、[互操作](https://github.com/miik-su/MoonTelemetry/actions/runs/49801173870) | 两次请求间隔 2,002 ms |
| 发布源码 9d32def | [Native](https://github.com/miik-su/MoonTelemetry/actions/runs/49801637712)、[生命周期](https://github.com/miik-su/MoonTelemetry/actions/runs/49801637924)、[互操作](https://github.com/miik-su/MoonTelemetry/actions/runs/49801637597)、[变异回归](https://github.com/miik-su/MoonTelemetry/actions/runs/49801637638) | 两次请求间隔 2,003 ms |

两次 Native 关键检查各通过 Ubuntu 113 项、Windows 111 项。下游持续 503 并要求等待 2 秒，
配置允许重试一次。上表为 3,500 ms 排空预算，缩至 150 ms 时均只有首次请求。
两种预算下均验证了最终关闭事件。未重跑全量套件或 24 小时负载，
[历史长测](../0.1.5/README.md)对应 0.1.5。

## 独立安装

Windows x64 / MSVC，moonc 1.0.0-rc1+3c0520448。独立调用方从注册表安装固定版本，
依赖树、归档摘要及公开版本函数均核对通过，一条日志完成 Protobuf 往返。
从下载包构建的独立 Collector 通过就绪、凭据隔离、合法接收与 JSONL 落盘检查。
包内[三项停机回归](../../../tests/integration/drain_retry_test.mbt)全部通过。
编译时上游 async 的 fs.c 出现 EINVAL 宏重定义警告 C4005，构建成功。
