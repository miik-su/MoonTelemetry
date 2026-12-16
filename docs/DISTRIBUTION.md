# 发布与使用

已发布 [0.1.5](https://mooncakes.io/docs/miik-su/moontelemetry%400.1.5)，目标为 Native。
见[源码标签](https://github.com/miik-su/MoonTelemetry/tree/v0.1.5)及[独立安装与 Collector 验证](results/0.1.5/README.md)。注册表模块为
[`miik-su/moontelemetry`](https://mooncakes.io/docs/miik-su/moontelemetry)。
发布身份须具有该命名空间的权限。已固定源码基线 v0.1.2 指向 7e284fa。
版本可用性以 Mooncakes 查询为准。
历史版本的标签与验证见[0.1.4 发布核对](RELEASE_0.1.4.md)。
以下 0.1.4 的安装记录不覆盖后续的访问控制及自身指标改动。
Mooncakes [0.1.4](https://mooncakes.io/docs/miik-su/moontelemetry%400.1.4) 已发布。
[独立项目安装与运行](results/2026-11-28/README.md)在 Windows Native 验证通过。

## 从源码运行

从当前 main 构建时，使用 `moon 0.1.20261126` / `moonc 1.0.0-rc1+3c0520448` 和 Native C 编译器。
Windows 使用 MSVC，Linux 使用 C 编译器及 async HTTPS 所需系统库。
先用 `moon version --all` 确认实际工具链；本机系统版本可能与 CI 不同。

```sh
moon update
moon check --target native
moon run examples/codec-demo --target native
moon run cmd/moontelemetry --target native -- validate --config examples/collector.json
moon run cmd/moontelemetry --target native -- run --config examples/collector.json
```

另开终端执行 `moon run examples/sdk-demo --target native` 可发送真实 SDK 遥测。
codec-demo 无需网络服务，直接验证公开协议 API 的 JSON→Protobuf→模型往返。

## 作为库使用

在调用方模块执行：

```sh
moon add miik-su/moontelemetry@0.1.5
```

调用方 `moon.pkg`：

```moonbit
import {
  "miik-su/moontelemetry/core/data",
}

pkgtype(kind: "executable")
```

将 [codec-demo/main.mbt](../examples/codec-demo/main.mbt) 复制为调用方的 `main.mbt`，
运行 `moon run . --target native`。公开接口在各包的 `pkg.generated.mbti` 中：
协议使用 `core/data`，配置使用 `config`，运行服务使用 `service`，插件契约使用
`core/component`。导入包路径，不直接导入单个 `.mbt` 文件。

## 发布前核对

本地打包核对使用 Windows 自带的 `tar` 或 Linux 的 `unzip` 读取归档清单：

```sh
moon run tools/check_distribution.mbtx --target native
```

结果记录包内必要声明、已知凭据／缓存路径排除、CLI 版本一致性和本次 ZIP 哈希。
它不扫描所有文件内容中的秘密，也不证明完整依赖包完整性或无已知漏洞。
以下是包含注册表预检的发行核对步骤。

```sh
moon run tools/generate_metadata.mbtx
moon fmt --check
moon info
git diff --exit-code -- '**/pkg.generated.mbti'
moon check --target native
moon test --target native -p core/component
moon test --target native -p cli
moon run examples/codec-demo --target native
moon package --list
moon publish --dry-run
```

这是版本／打包相关的关键检查，不是全量测试。独立 CI 另外覆盖主要包、互操作与故障。
历史负载文件保留原始被测提交，不能改成新版本测量。打包列表需包含 LICENSE、NOTICE、
THIRD_PARTY_NOTICES.md、源码、C shim、示例及 fixtures 来源说明；不得包含 `.env`、
凭据、真实遥测、`_build`、`target` 或 `.mooncakes`。`moon.mod` 已显式指定 README。

确认 `moon login` 登录身份与 `miik-su` 一致后，执行 `moon publish`；随后使用
`moon search miik-su/moontelemetry --limit 5` 确认实际版本，并在独立调用方执行固定版本
安装与示例。不要将登录令牌、credentials.json 或收款信息提交仓库。

## 固定交付版本

每次发行记录通过检查的源码标签和完整 SHA。GitHub 与 Mooncakes 模块对应同一交付基线。
如使用可选 Gitlink 镜像，
也需保持一致。八月黑客松不要求 Gitlink。后续修复使用新版本，
不要移动已发布标签。原始验证数据仍引用实际测量的历史提交。
同步步骤见 [Gitlink 同步](GITLINK.md)，证据范围见 [验证记录](VALIDATION.md)。
