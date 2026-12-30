# 发布与使用

当前候选源码版本为 0.1.10（未发布），目标为 Native。已发布版本 0.1.9 与候选源码不同；禁止复用旧标签或注册表版本。注册表模块为
[`miik-su/moontelemetry`](https://mooncakes.io/docs/miik-su/moontelemetry)。
版本可用性以 Mooncakes 查询为准。当前 0.1.9 的 GitHub 标签与 Mooncakes 发布包有固定
源码与校验记录；GitHub Release 页面与标签是不同对象，0.1.9 没有独立 GitHub
Release 对象或预编译 CLI 附件（截至 2026-12-27 核对）。历史版本见 [0.1.5 安装与负载验证](results/0.1.5/README.md)
和 [0.1.4 发布核对](RELEASE_0.1.4.md)。历史结果不覆盖 0.1.6 的停机修复。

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
moon add miik-su/moontelemetry@0.1.9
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

独立二进制交付之前，按目标平台生成实际链接库／SDK 运行库清单（Linux `ldd`、macOS `otool -L`、Windows `dumpbin /DEPENDENTS`，并保留静态链接输入／工具链 CREDITS）。逐一核对许可证、版权与例外文本，随分发包附必要声明。动态库清单不等于静态链接清单；源码归档的依赖报告不代表二进制许可合规。未完成这些核对时不发布预编译附件。

对同一个候选 SHA，发布前须确认 Native key checks (Linux/Windows)、macOS 检查及 `full_suite`（Linux/macOS）、覆盖反馈变异回归、官方 Collector 互操作、Native 生命周期、Linux Compose/TLS 和 Native sanitizer 均成功；不能使用历史标签的结果替代。版本标签触发整仓检查，但应在打标签前手动运行；新版本注册表安装需在发布后独立消费校验。当前候选的远端结果及新包未完成，不能宣称已发布。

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
