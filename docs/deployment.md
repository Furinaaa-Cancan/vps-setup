# 从新 VPS 到首次连接

## 部署前检查

- 服务商面板中选择 Ubuntu 24.04 LTS，将自己的 SSH 公钥加入新实例。
- 记下分配的公网 IPv4，在 Mac 上确认可以用密钥以 root 身份登录。
- 在 Mac 上准备 Git、jq、Python 3 和能生成 PNG 的 qrcode 库。
- 准备 Shadowrocket，用于导入节点和分别验证 TCP、UDP 两条线路。

这套流程面向空白 VPS。已有服务的主机需要先核对防火墙规则和现有 sing-box 配置，脚本会重置 UFW，并覆盖代理配置和节点凭证。

## 在 Mac 上准备工具

如果已使用 Homebrew，可以用 `brew install jq` 安装 jq。Python 包可装在虚拟环境中。下面的命令从仓库根目录运行，激活后的环境供部署脚本调用。

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install 'qrcode[pil]'
jq --version
python -c 'import qrcode; from PIL import Image'
```

把下面的示例地址替换成自己的 VPS 地址。首次 SSH 登录时，可在服务商控制台核对服务器的主机密钥指纹。

```bash
VPS_IP=203.0.113.10
ssh -o BatchMode=yes "root@$VPS_IP" 'id -u; cat /etc/os-release'
```

预期用户 ID 为 0，系统为 Ubuntu 24.04。若使用 Shadowrocket 且 SSH 连接卡住，见[路由排查](troubleshooting.md)。

## 执行部署

```bash
./setup-vps.sh "$VPS_IP"
```

| 顺序 | 位置 | 脚本执行的操作 |
| --- | --- | --- |
| 1 | Mac | 检查依赖。能从 en0 取得网关时，为 VPS 添加临时主机路由，退出时清理。 |
| 2 | VPS | 上传并运行 init.sh，配置时区、系统更新、BBR、SSH、UFW、fail2ban 和自动安全更新。 |
| 3 | VPS | 安装缺失的 sing-box，生成 UUID、Reality 密钥对、short ID 和 Hy2 密码。首次部署生成 Hy2 自签证书。 |
| 4 | VPS | 写入 /etc/sing-box/config.json，执行 sing-box check，通过后设置开机启动并重启服务。 |
| 5 | Mac | 拉回配置，生成两个节点链接、两张二维码和凭证文件，打开二维码。 |

## 导入和验收

先在 VPS 检查服务与两个监听端口。

```bash
ssh "root@$VPS_IP" 'systemctl is-active sing-box && ss -ltnp "sport = :443" && ss -lunp "sport = :443"'
```

确认输出包含 `active`、TCP 443 的 `LISTEN` 和 UDP 443 的 `UNCONN`，两个端口均由 sing-box 持有。然后在 iPhone 的 Shadowrocket 分别导入两张二维码，依次选择两个节点，用同一条代理规则访问同一个网站。开启 iCloud 同步的 Mac 可直接使用同步后的节点。

| Mac 上的产物（仓库根目录） | 用途 |
| --- | --- |
| `QR-VLESS-Reality.png` | 导入 TCP 节点 |
| `QR-Hysteria2-Brutal.png` | 导入 UDP 节点。历史配置使用下行 30 / 上行 10 Mbps，导入后可在客户端核对是否生效 |
| `凭证-当前.txt` | 保存两个节点链接和连接参数，可导入密码管理器 |
| `singbox-config.json` | 服务器配置副本，含 Reality 私钥及 Hy2 密码 |

二维码也携带访问凭证。将凭证和配置备份放入私有存储，扫码后可移除多余本地副本。这四个文件名均由 .gitignore 排除。
