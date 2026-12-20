# MoonTelemetry 0.1.9 验证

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
