# VPS 自建科学上网（sing-box 一键部署）

> 私有仓库 · 自用 · Ubuntu 24.04 + sing-box (VLESS+Reality+Vision / Hysteria2)

## 一句话流程

面板创建 VPS → 拿到 IP → `./setup-vps.sh <IP>` → iPhone 扫二维码 → 完成（约 5 分钟）。

## 仓库内容

| 文件 | 说明 |
|---|---|
| **`setup-vps.sh`** | 主入口，一键部署脚本（本地编排） |
| `init.sh` | 系统层初始化（被 setup-vps.sh 调用） |
| **`SOP-下次重装直接照做.md`** | 完整流程文档 + 踩坑记录 + 命令速查 |
| `VPS安装手册.tex` / `.pdf` | 早期 LaTeX 手册（含已弃用的 3x-ui 流程，存档用） |
| `.gitignore` | 排除敏感文件（凭证 / 配置 / 二维码） |

## 不在仓库里的东西（敏感，需另存密码管理器）

- `凭证*.txt` —— UUID / Reality 公私钥 / Hysteria2 密码
- `singbox-config.json` —— 服务端实例配置
- `QR-*.png` —— 节点二维码（PNG 编码了完整链接）

每次 `setup-vps.sh` 运行后会生成这些文件，**用完导入到 Shadowrocket / 密码管理器后立即删除**。

## 首次拉到新机器后的准备

```bash
# 1. clone
git clone git@github.com:<你的用户名>/vps-setup.git
cd vps-setup

# 2. 安装本地依赖（仅首次）
brew install jq
pip3 install 'qrcode[pil]'

# 3. 跑
./setup-vps.sh <你的VPS的IP>
```

## 客户端踩坑（Shadowrocket on Mac）

部署完 VPS 后，Mac 端 Shadowrocket（TUN 模式 / fake-ip）会有两个非常隐蔽的坑，独立于 VPS：

### 坑 1：新 VPS IP 第一次连接被劫持

**现象**：SSH 卡在 `Connection timed out during banner exchange`；TCP 握手成功但应用层卡死。

**判断**：`route -n get <VPS_IP>` 看到 `interface: utun*`。

**永久解（推荐）**：在 Shadowrocket 当前配置（如 `default.conf`）的 `[Rule]` 段顶部加一行：

```
DST-PORT,22,DIRECT
```

这一条规则适配任何新 VPS IP，不用每换机房就改。

### 坑 2：换 WiFi 后全网瘫痪（死路由）

**现象**：所有网站 ERR_TUNNEL_CONNECTION_FAILED；`ping VPS` 报 `Network is unreachable`；`nc` 报 `Can't assign requested address`。

**根因**：之前用过临时绕过命令 `sudo route -n add -host <VPS_IP> <gateway>`，换 WiFi 后老 gateway 失效，这条静态路由变成死路由，连 Shadowrocket 自身发往 VPS 的代理流量也撞死路由。

**判断信号**：`ifconfig en0` 的 IP 网段 ≠ `route -n get <VPS_IP>` 显示的 gateway 网段。

**修复**：

```bash
sudo route -n delete -host <VPS_IP>
```

**预防**：永远不要长期保留手工 `sudo route add`，加完临时路由解决眼前问题后**立刻删掉**，靠 Shadowrocket 规则做永久解（见坑 1）。

## 完整说明

详见 [`SOP-下次重装直接照做.md`](./SOP-下次重装直接照做.md)：
- §0 方案总览（选型理由）
- §2 重装流程（手动版本）
- §4 踩过的坑（避坑速查）
- §5 运维命令
- §7 一键脚本 = 这些命令的合并
