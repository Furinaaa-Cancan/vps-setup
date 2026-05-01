# 从新 VPS 到首次连接

## 部署前检查

- 服务商面板中选择 Ubuntu 24.04 LTS，将自己的 SSH 公钥加入新实例。
- 记下分配的公网 IPv4，在 Mac 上确认可以用密钥以 root 身份登录。
- 在 Mac 上准备 Git、jq、Python 3 和能生成 PNG 的 qrcode 库。
- 准备 Shadowrocket，用于导入节点和分别验证 TCP、UDP 两条线路。

这套流程面向空白 VPS。已有服务的主机需要先核对防火墙规则和现有 sing-box 配置，脚本会重置 UFW，并覆盖代理配置和节点凭证。
