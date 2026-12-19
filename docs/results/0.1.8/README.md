# MoonTelemetry 0.1.8 验证

项目署名为 miik-su。使用 `git shortlog -sn b18a741` 复核历史署名映射。
旧版本 [0.1.7](../0.1.7/README.md) 的安装记录及 [0.1.5](../0.1.5/README.md) 的长测数据仅对应各自版本。

## 核心回归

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
