# vps-setup

在 Mac 上运行一条命令，通过 SSH 把一台新装的 Ubuntu 24.04 VPS 配成 sing-box 节点。iPhone 用 Shadowrocket 扫码导入，也可以通过 iCloud 同步到 Mac。

## 快速开始

1. 在服务商面板创建 Ubuntu 24.04 实例，加入自己的 SSH 公钥，确认可以用密钥以 root 身份登录。
2. 在 Mac 安装 jq、Python 3 和 qrcode。第一次使用请先看[部署指南](docs/deployment.md)。
3. 在终端运行以下命令，把示例地址改成新 VPS 的公网 IPv4。

```bash
git clone https://github.com/Furinaaa-Cancan/vps-setup.git
cd vps-setup
./setup-vps.sh 203.0.113.10
```

**适用于空白 VPS。** 脚本会重置 UFW、更新系统软件并写入 sing-box 配置。对同一实例重跑会生成新的节点凭证，原有客户端需要重新导入。

## 部署后会得到什么

| Shadowrocket 节点 | VPS 入口 | 如何验证 |
| --- | --- | --- |
| `VPS-Reality` | TCP 443 · VLESS + Reality + Vision | 选择该节点，通过代理打开网页 |
| `VPS-Hy2-Brutal` | UDP 443 · Hysteria2 | 切换节点，再访问同一网页 |

[setup-vps.sh](setup-vps.sh) 在 Mac 上编排部署，通过 SSH 调用 [init.sh](init.sh) 初始化系统。随后它安装 sing-box、生成节点凭证、校验配置并重启服务，最后把二维码和配置备份写到本地。两条线路共用一台 VPS 和同一个出口。

## 使用文档

- [部署与首次验收](docs/deployment.md) · 本地准备、脚本执行顺序、产物、客户端实测。
- [日常运维](docs/operations.md) · 查看服务与日志、检查端口、备份、升级和轮换凭证。
- [连接与流量排查](docs/troubleshooting.md) · SSH 路由、单协议故障、线路对照记录和计费代理分流。
