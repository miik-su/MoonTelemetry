# MoonTelemetry 0.1.9 验证

2026-12-20 发布 [Mooncakes 0.1.9](https://mooncakes.io/docs/miik-su/moontelemetry%400.1.9)。
[v0.1.9](https://github.com/miik-su/MoonTelemetry/tree/v0.1.9) 指向 `4f3d157d376d1b1875e1f0590afdc4eaafc25454`。
本次独立安装记录在发布后另行提交。

Windows Native 独立项目从注册表下载，SHA-256 与发布包一致。版本断言、Protobuf
往返和 CA 配置解析通过。安装包内 CLI 报告 0.1.9，鉴权和 JSONL 投递示例通过，
HTTP 边界、CA 文件预检及请求预算回收共 3/3 通过。上游 async 编译时出现
MSVC C4005（EINVAL 重定义）警告，构建成功。详见[命令及输出](consumer-install.json)。

## 发布源码 main 检查

12 个包逐包验证，Ubuntu 121 项、Windows 119 项通过。早期 Linux 检查发现
400 响应先于请求预算释放，已在 [1ac70af](https://github.com/miik-su/MoonTelemetry/commit/1ac70af) 调整顺序，原断言保留。

- [Native shim sanitizers and advisory watch](https://github.com/miik-su/MoonTelemetry/actions/runs/50626676786) 通过
- [Coverage guided mutation regression](https://github.com/miik-su/MoonTelemetry/actions/runs/50626676753) 通过
- [Official Collector interoperability](https://github.com/miik-su/MoonTelemetry/actions/runs/50626676707) 通过
- [Native lifecycle fault checks](https://github.com/miik-su/MoonTelemetry/actions/runs/50626676669) 通过
- [Linux Compose and TLS deployment checks](https://github.com/miik-su/MoonTelemetry/actions/runs/50626676692) 通过
- [macOS Native and optional full suite](https://github.com/miik-su/MoonTelemetry/actions/runs/50626676673) 通过
- [Native key checks](https://github.com/miik-su/MoonTelemetry/actions/runs/50626676672) 通过

## 接收端与出口

Windows Native 专项覆盖 [HTTP 边界](../../../tests/integration/framing_test.mbt)、
[鉴权顺序与 100 Continue](../../../tests/integration/http_semantics_test.mbt) 和
[自定义 CA](../../../tests/integration/custom_ca_test.mbt)。可从项目根目录复查：

```sh
moon test tests/integration/framing_test.mbt tests/integration/http_semantics_test.mbt tests/integration/custom_ca_test.mbt --target native
```

普通本地测试检查 CA 配置和文件预检。真实 TLS 握手由
[Linux 部署检查](https://github.com/miik-su/MoonTelemetry/actions/runs/50625800782) 在临时 Nginx 服务上验证，
包括默认拒绝、显式信任成功、主机名不匹配拒绝、代理大字段拒绝及三信号转发。

## 安全检查范围

[原生安全检查](https://github.com/miik-su/MoonTelemetry/actions/runs/50625897294)
对两个 Linux C 接口启用 ASan、UBSan，检查权限与 RSS，并查询三个直接依赖仓库发布的安全公告。
未执行独立渗透测试或完整供应链审计。本轮保持逐包 CI，未手动运行整仓测试或 24 小时负载。
