# MoonTelemetry 0.1.8 验证

2026-12-19 发布 [Mooncakes 0.1.8](https://mooncakes.io/docs/miik-su/moontelemetry%400.1.8)。
[v0.1.8](https://github.com/miik-su/MoonTelemetry/tree/v0.1.8) 指向 `9021744cdba60f4c456dea81c1896f827d1d8b70`。
本页的安装证据在发布后单独提交。

## Windows Native 独立项目

从注册表安装后，下载归档与发布包 SHA-256 一致。独立调用方核对版本、日志 Protobuf
往返以及连续两次清理返回 1、0，随后批次为空。安装包内 CLI 报告 0.1.8，
鉴权示例与强制关停测试 1/1 通过。鉴权示例需先构建 Release CLI。
MSVC 编译上游 async 时提示 EINVAL 重定义 C4005，构建成功。
详见[校验值、命令和输出](consumer-install.json)。

## 发布源码 main 自动检查

- [Official Collector interoperability](https://github.com/miik-su/MoonTelemetry/actions/runs/50468347091) 通过
- [macOS Native and optional full suite](https://github.com/miik-su/MoonTelemetry/actions/runs/50468347036) 通过
- [Native lifecycle fault checks](https://github.com/miik-su/MoonTelemetry/actions/runs/50468347063) 通过
- [Coverage guided mutation regression](https://github.com/miik-su/MoonTelemetry/actions/runs/50468347118) 通过
- [Native key checks](https://github.com/miik-su/MoonTelemetry/actions/runs/50468347167) 通过

项目署名为 miik-su。使用 `git shortlog -sn b18a741` 复核历史署名映射。
旧版本 [0.1.7](../0.1.7/README.md) 的安装记录及 [0.1.5](../0.1.5/README.md) 的长测数据仅对应各自版本。

## 核心回归

发布前本机以下专项测试共 5 项，全部通过。

从仓库根目录执行 `moon test service/shutdown_reservation_wbtest.mbt processor/batch.mbt exporter/retry_test.mbt --target native`。
检查强制清理重复执行、队列与批次预算回收和 HTTP 日期延迟。
CI 保持逐包检查。整仓测试仍需手动选择，本次不重复 24 小时长测。

## protobuf 0.1.3 来源

将注册表 ZIP 的 SHA-256 与 [依赖策略](../../../tools/dependency-policy.json) 核对，
再对解压的每个文件执行 `git hash-object --no-filters -- <文件>`。
将相对路径及对象 ID 与[上游固定提交](https://github.com/moonbitlang/protoc-gen-mbt/tree/07699802f6db381fa3795b7f820ad497017a5179/lib)
的 `git ls-tree -r HEAD:lib` 结果比较。双方均为 49 个文件，全部一致，无多余或缺失文件。
见[逐文件记录](protobuf.json)。此核对只说明文件内容一致，不能证明发布构建过程。
许可证和 LLVM 例外另见[第三方声明](../../../THIRD_PARTY_NOTICES.md)。
