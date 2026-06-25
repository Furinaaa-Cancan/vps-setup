# VPS 自建科学上网（sing-box 一键部署）

> **私有仓库 · 自用 · 已实战验证**
> Ubuntu 24.04 + sing-box (VLESS+Reality+Vision / Hysteria2)
> 最近更新：2026-06-19

## 这个仓库是什么

一套**给单人自用**的、从零到可用的科学上网部署工具。目标是：
- 拿到一台空白的 Ubuntu 24.04 VPS → 一条命令 → 5 分钟内完成所有配置
- 拒绝任何 Web 面板（3x-ui / X-UI 等），纯 sing-box CLI，攻击面最小
- 所有踩过的坑都文档化，下次重装 / 换机房零摸索

## 一句话流程

面板创建 VPS → 拿到 IP → `./setup-vps.sh <IP>` → iPhone 扫二维码 → 完成（约 5 分钟）。

## 目录

- [架构 & 选型](#架构--选型)
- [仓库内容](#仓库内容)
- [首次准备](#首次拉到新机器后的准备)
- [部署流程](#部署流程详解)
- [部署完成后验证](#部署完成后验证)
- [客户端配置（iPhone / Mac）](#客户端配置iphone--mac)
- [⚠️ 客户端踩坑（必读）](#客户端踩坑shadowrocket-on-mac--重点)
- [运维命令速查](#运维命令速查)
- [故障排查决策树](#故障排查决策树)
- [⚠️ 已知问题（线路层）](#已知问题实战记录)
- [备份与密钥轮换](#备份与密钥轮换)
- [安全考量](#安全考量)
- [何时换供应商](#何时换供应商不是何时换协议)
- [FAQ](#faq)

---

## 架构 & 选型

### 流量路径

```
┌──────────────┐    ┌────────────────┐    ┌──────────────┐    ┌──────────┐
│  Mac/iPhone  │───▶│  Shadowrocket  │───▶│  VPS:443     │───▶│  互联网  │
│  浏览器/应用 │    │  (TUN, fake-ip)│    │  sing-box    │    │  目标站  │
└──────────────┘    └────────────────┘    └──────────────┘    └──────────┘
                          │  规则                  │
                          │  ├ DST-PORT,22,DIRECT │ ┌─ TCP 443 → VLESS+Reality+Vision (伪装 microsoft.com)
                          │  └ 其它流量 → 代理     │ └─ UDP 443 → Hysteria2 (自签 + 伪装 bing.com)
                          ▼                        ▼
                       en0 直出                  GFW 看到的全是
                       （SSH/直连）              「访问 microsoft.com 的正常 TLS」
```

### 选型矩阵

| 层 | 选型 | 理由 |
|---|---|---|
| 供应商 | 极络云（VirtFusion 面板）| 现用；速度不满意时直接换机房，不要折腾协议 |
| 系统 | Ubuntu 24.04 LTS Minimal | LTS 到 2029，资源占用低，apt 生态完整 |
| 代理核心 | **sing-box**（拒绝 3x-ui 面板）| 单二进制 + 单 JSON 配置，无 Web 面板暴露，攻击面最小 |
| 主协议 | **VLESS + Reality + xtls-rprx-vision**（TCP 443）| 抗 GFW 主动探测最强；Reality 把握手伪装成访问 microsoft.com |
| 备协议 | **Hysteria2**（UDP 443，自签证书）| 基于 QUIC，高丢包/弱网链路上速度更优；伪装成 bing.com 上的 H3 |
| 加密 | TLS 1.3 (Reality) + 自签 ECDSA (Hy2) | 无需买域名 / 申请证书 |
| 客户端 | Shadowrocket（iOS / Mac iCloud 同步）| 原生支持以上两种协议；订阅一次 iOS+Mac 共用 |
| 系统加速 | BBR + fq | TCP 拥塞控制升级，回国线路上吞吐 +30% 起 |
| 安全 | UFW + fail2ban + SSH 密钥登录 | 拒绝密码登录，自动封禁暴破 IP |

### 设计权衡

**为什么不用 Trojan / V2Ray / WireGuard？**
- Trojan：依赖真实域名 + Let's Encrypt 证书，多一层维护，且 SNI 暴露真实域名 → 抗封锁不如 Reality
- V2Ray：sing-box 是它的现代继任者，性能 + 功能都更好
- WireGuard：UDP 单端口、协议特征明显、容易被 QoS / 封锁，回国不实用

**为什么部署两个协议？**
- VLESS+Reality 抗审查最强（GFW 主动探测都过不去），但走 TCP，丢包链路不优
- Hysteria2 走 UDP/QUIC，丢包恢复快，速度上限更高，但 UDP 更易被运营商 QoS
- 同一 VPS 同一端口（443），TCP/UDP 双开互不冲突，按当时网络状况自由切换

**性能上限**：当前 VPS 60 Mbps + 美西 4837/CMI 普通线路。**算法层已经是最优** —— 速度不满意请换 BandwagonHost CN2 GIA / 香港 CMI，不要折腾换协议（详见[何时换供应商](#何时换供应商不是何时换协议)）。

> **协议红鲱鱼警告（反复踩的坑）**：慢的时候第一反应总想「是不是换个协议/算法就好了」（VLESS → 换算法 → AnyTLS → …）。**不是。** 协议是跑在管子里的水，**管子粗细（线路）和阀门（限速）由基础设施决定，任何协议都改不了**——VPS 本机 Ookla 裸测（不走任何协议）只有 8M 就是铁证；[对照实验](#已知问题实战记录)里人家的快代理也没用任何独门协议。协议唯一能影响的是**抗丢包**（丢包线 Hysteria2/UDP > Reality/TCP；`AnyTLS` 走 TCP，在丢包线上和 Reality 一样会崩，救不了）。**「是不是 XX 协议」这个念头，是最爱碰、最不可能是病根的那一层。**

---

## 仓库内容

### 进仓库的文件（公开 / 无敏感信息）

| 文件 | 用途 | 何时改 |
|---|---|---|
| **`setup-vps.sh`** | 主入口，一键部署脚本（本地编排） | 流程逻辑变更时 |
| `init.sh` | 系统层初始化（BBR / UFW / fail2ban / SSH 加固 / 自动更新） | 系统级配置变更时 |
| **`SOP-下次重装直接照做.md`** | 完整流程文档 + 命令速查 + 详细踩坑记录 | 踩到新坑时 |
| `README.md` | 你正在读的这份 | 用户入口流程或踩坑变更时 |
| `.gitignore` | 排除敏感文件 | 新增敏感文件类型时 |

### 不进仓库的本地文件（敏感 / 生成物，已被 .gitignore 排除）

| 文件 | 包含 | 处理 / 注意 |
|---|---|---|
| `凭证-当前.txt` | 当前部署的全套密钥 + SSH/运维命令速查 | 存入密码管理器后安全删除 |
| `singbox-config.json` | 服务端完整配置（含所有密钥），脚本自动拉回备份 | 定期归档 |
| `QR-VLESS-Reality.png` | VLESS-Reality 订阅二维码（主线路） | 扫完即删 / 绝不分享 |
| `QR-Hysteria2-Brutal.png` | Hysteria2 + Brutal 订阅二维码（提速线路） | 同上 |
| `friend.yaml` | 分享给朋友的 Clash/Mihomo 配置（含密钥） | 不传公开渠道 |
| `clash-自用.yaml` | 自用 Mihomo 配置（Reality + Hy2-Brutal 两节点） | 同 friend.yaml |
| `archive/` | 已弃用的早期 LaTeX 手册（本地存档） | 可随时删，仅留存 |

> **结构思路**：进仓库的只有上面那 5 个「源文件」（脚本 + 文档）；其余全是**本地生成的敏感产物**（密钥 / 二维码 / 客户端配置 / 服务端备份），由 `.gitignore` 统一挡在仓库外。换台 Mac `clone` 仓库后，跑一次 `./setup-vps.sh <IP>` 就会重新生成这些本地文件。

### 安全约束（铁律）

1. **每次新装 VPS：UUID / Reality 密钥对 / short_id / Hy2 密码全部重新生成**，绝不复用旧的。`setup-vps.sh` 里已经写死这一行为，不需要人工注意。
2. **二维码 PNG 等同凭证**。PNG 文件被解析就能直接得到完整订阅链接（含密钥）。绝不传到云相册 / 微信图床 / 邮件附件。
3. **`凭证-当前.txt` 用完即删**。导入到 1Password / Bitwarden 之类的密码管理器后立即 `srm`（安全删除，不留磁盘残留）。
4. **每年至少轮换一次密钥**（详见[备份与密钥轮换](#备份与密钥轮换)）。

---

## 首次拉到新机器后的准备

只在**新 Mac 第一次使用本仓库**时做，做完之后所有 VPS 部署都靠 `./setup-vps.sh` 一条命令。

### 1. Clone 仓库

```bash
# 用 SSH 协议（推荐，免密码）
git clone git@github.com:Furinaaa-Cancan/vps-setup.git
cd vps-setup

# 或者用 HTTPS（每次 push 要输 token）
git clone https://github.com/Furinaaa-Cancan/vps-setup.git
```

### 2. 安装本地依赖

```bash
# Homebrew（如果没有先装）
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"

# jq —— 解析脚本内 JSON
brew install jq

# python3 + qrcode —— 生成二维码 PNG
# macOS 自带 python3，直接装库
pip3 install 'qrcode[pil]'

# 验证
jq --version           # 应输出版本号
python3 -c "import qrcode; print(qrcode.__version__)"
```

### 3. SSH 密钥（如果没有 / 想换新的）

```bash
# 生成 ed25519 密钥对（比 RSA 更短更安全）
ssh-keygen -t ed25519 -C "mac-local-$(date +%Y%m%d)"
# 一路回车（不设 passphrase 方便脚本免交互；如果你装了 ssh-agent 想加密码也可以）

# 看公钥
cat ~/.ssh/id_ed25519.pub
```

把公钥内容（`ssh-ed25519 AAAA... mac-local`）粘到 **VirtFusion 面板 → SSH 密钥管理 → 添加密钥**。命名建议 `mac-local-<日期>`，方便日后审计。

### 4. Shadowrocket 永久规则（一次配好，所有未来 VPS 都受益）

打开 Shadowrocket → 配置标签 → 点击当前 `default.conf`（点文件名进入编辑器）→ 找到 `[Rule]` 段 → **在该段最顶部**插入：

```
DST-PORT,22,DIRECT
```

保存返回 → 关闭代理再打开。这一条规则让所有 SSH（22 端口）流量绕开 Shadowrocket TUN，避免[新 VPS IP 被劫持](#坑-1新-vps-ip-第一次连接被劫持)。

### 5. 验证准备就绪

```bash
# 仓库 OK？
ls -la setup-vps.sh init.sh   # 都应该存在

# SSH 密钥 OK？
ls -la ~/.ssh/id_ed25519      # 应该存在

# 依赖 OK？
command -v jq && python3 -c "import qrcode" && echo "✅ 准备就绪"
```

输出 `✅ 准备就绪` 就可以跑 `setup-vps.sh` 了。

---

## 部署流程详解

### 在面板创建 VPS（手动 2 分钟）

VirtFusion 面板 → 新建服务器，按下表填：

| 字段 | 推荐值 | 说明 |
|---|---|---|
| 名称 | 任意（如 `vps-la-01`）| 自己看的标识 |
| 主机名 | 留空 | 不重要 |
| 时区 | Asia/Shanghai (UTC+8) | 与本地一致便于看日志 |
| 操作系统 | **Ubuntu 24.04 LTS Minimal** | 必选，脚本只支持这个 |
| 交换空间 | 1 GB | sing-box 内存压力小，1G 够用 |
| SSH 密钥 | **全部勾选**（含你刚加的 mac-local）| 脚本依赖密钥登录 |

创建完成后**记下分配到的 IP 地址**，下一步用。

### 跑一键脚本（自动 3-5 分钟）

```bash
cd /Volumes/Seagate/VPS安装   # 或你 clone 的位置
./setup-vps.sh <新分配的IP>
```

脚本会按顺序执行 6 步，每步会打印进度：

| 步骤 | 做什么 | 耗时 |
|---|---|---|
| `[1/6]` | 加临时路由（绕开 Shadowrocket fake-ip）| 即时 |
| `[2/6]` | 上传 `init.sh` 并远程执行（系统加固）| ~60s |
| `[3/6]` | 远程装 sing-box，生成全套新密钥，写 config，启动 | ~90s |
| `[4/6]` | 拉回 `singbox-config.json` 做本地备份 | 即时 |
| `[5/6]` | 本地用 python+qrcode 生成两张二维码 PNG | 即时 |
| `[6/6]` | 写 `凭证-当前.txt`，打开二维码预览 | 即时 |

脚本退出时会**自动清理第 1 步加的临时路由**（`trap EXIT`），不会留任何会变成"死路由"的隐患（详见[坑 2](#坑-2换-wifi-后全网瘫痪死路由)）。

### 脚本输出的产物

跑完后本地目录会多出三个文件（在 .gitignore 里，不会进仓库）：

```
QR-VLESS-Reality.png      ← 主线路二维码
QR-Hysteria2.png          ← 备用线路二维码
凭证-当前.txt              ← 完整凭证 + 运维命令速查
singbox-config.json        ← 服务端配置备份（自动从 VPS 拉回）
```

二维码会自动用「预览」打开，等你拿手机扫。

## 部署完成后验证

跑完 `setup-vps.sh` 不等于"代理真的能用"。按以下顺序验证：

### 1. 服务端验证（脚本内已自检，但可手工复查）

```bash
ssh root@<VPS_IP> 'systemctl is-active sing-box && ss -tlnp | grep :443 && ss -ulnp | grep :443'
```

期望输出：
```
active
LISTEN 0 ... :::443  ← TCP（VLESS+Reality）
UNCONN 0 ... :::443  ← UDP（Hysteria2）
```

只要 `active` + 两个 443 监听都在，服务端就 OK。

### 2. 客户端导入

- **iPhone**：Shadowrocket → 扫二维码（Mac 屏幕上的两张 PNG）→ 节点列表会出现 `VPS-Reality` 和 `VPS-Hy2`
- **Mac**：iCloud 同步开启 → iPhone 扫完几秒后 Mac Shadowrocket 自动出现同一组节点（**不要重复扫**）

### 3. 实际通断测试

启用 `VPS-Reality` 节点 → 用真实业务流量验证：

```bash
# 浏览器：访问 https://www.google.com、https://github.com → 通即 OK
# 终端：通过代理 curl
curl -x http://127.0.0.1:1086 -I https://www.google.com   # Shadowrocket 默认 HTTP 代理端口
```

切到 `VPS-Hy2` 重测一遍，两个都通才算完整通过。

### 4. 速度基线

```
fast.com 或 speedtest.net：
- VPS 60Mbps 上限 → 期望测出 50+ Mbps
- 测出 < 30 Mbps → 不是协议问题，是线路抖动 / 晚高峰，看几次趋势再判断
```

### 5. 清理敏感文件

确认两个节点都好用之后：

```bash
# 凭证已存进 1Password / Bitwarden 后：
cd /Volumes/Seagate/VPS安装
srm -v 凭证-当前.txt          # 安全删除（覆盖写后再 unlink）
# QR PNG 不删可以，反正在加密盘里且 .gitignored，但导入完手机也用不到了
rm -f QR-*.png
```

## 客户端配置（iPhone / Mac）

### iPhone Shadowrocket

1. **首次扫码**：Mac 屏幕显示二维码 → iPhone Shadowrocket 主页 → 右上角 `+` → 扫描二维码
2. **两个节点都扫一次**：`VPS-Reality`（主用）+ `VPS-Hy2`（备用）
3. **iCloud 同步**：设置 → iCloud → 启用，让 Mac 端自动同步同一份配置

### Mac Shadowrocket

- **不要重新扫码** —— iCloud 同步会从 iPhone 拉过来
- 第一次启用代理时会请求 **网络扩展权限**（系统设置 → 网络扩展），同意一次即可
- 模式选 **配置（TUN）** —— 全局接管 default route，应用层 DNS 走 fake-ip

### 节点选择策略

| 场景 | 用哪个 | 原因 |
|---|---|---|
| 日常浏览 / Claude Code | `VPS-Reality` | 抗审查最强，长连接稳定 |
| 看 YouTube 4K / 大文件下载 | `VPS-Hy2` | 基于 QUIC，多流并发更快 |
| 网络丢包严重（如咖啡馆 WiFi）| `VPS-Hy2` | UDP 上 BBR 行为更宽松，丢包恢复快 |
| 怀疑 UDP 被运营商 QoS | `VPS-Reality` | 走 TCP 不易被识别 |

## 客户端踩坑（Shadowrocket on Mac）— 重点

VPS 部署本身很稳，但 Mac 端 Shadowrocket（TUN 模式 + fake-ip）有几个非常隐蔽的坑，独立于 VPS。**装完不读这一节，下次必踩。**

### 坑 1：新 VPS IP 第一次连接被劫持

**现象**
- `ssh root@<VPS_IP>` 卡在 `Connection timed out during banner exchange`
- 或者 TCP 端口探测通、ping 通，但应用层（TLS / SSH banner）卡死

**根因**
Shadowrocket TUN 模式默认接管 default route 到 `utun5`，对未知 IP 返回 fake-ip 段（`198.18.0.0/24`）。新 VPS IP 没在任何规则里 → 被默认接管 → TCP 握手是 Shadowrocket 自己假装应答，应用层数据真正发出去时就卡死。

**判断**
```bash
route -n get <VPS_IP>
```
看 `interface:` 字段 —— 是 `utun*` 即被劫持，是 `en0` 才正常。

**永久解（推荐 · 一次配好终身受益）**

打开 Shadowrocket → 配置 → 进入当前使用的 `default.conf`（点击文件名进入编辑） → 找到 `[Rule]` 段 → 在该段**最顶部**插入：

```
DST-PORT,22,DIRECT
```

保存 → 关闭代理再打开（让规则生效）。这一条规则覆盖任何新 VPS IP，不用每换机房就改。

**临时绕过（不得已用，⚠️ 用完必须删）**

```bash
sudo route -n add -host <VPS_IP> $(ipconfig getoption en0 router)
```

⚠️ **这条命令是定时炸弹**，详见坑 2。永久规则到位后立刻删：

```bash
sudo route -n delete -host <VPS_IP>
```

---

### 坑 2：换 WiFi 后全网瘫痪（死路由）

**现象**
- 浏览器所有网站打不开，错误是 `ERR_TUNNEL_CONNECTION_FAILED`
- `ping VPS` 报 `Network is unreachable`
- `nc -zv VPS 443` 报 `Can't assign requested address`
- `ssh VPS` 报 `Can't assign requested address`

**根因**
之前用过坑 1 的临时绕过命令 `sudo route add -host <VPS_IP> <gateway>`，把 VPS IP 静态指向了**当时那个 WiFi 的网关**（如 `192.168.5.1`）。换 WiFi 后 Mac 进了新网段（如 `10.42.0.0/16`），老网关 `192.168.5.1` 不可达，但静态路由还在。

后果：Shadowrocket 通过 TUN 接收到代理流量后，自己也要发 TCP 到 `<VPS_IP>:443` —— 也撞上这条死路由 → **整个代理瘫痪**（不只是 SSH）。

**判断信号（一眼识别）**

```bash
ifconfig en0 | grep "inet "    # 看本机网段
route -n get <VPS_IP>          # 看 gateway
```

两者**网段不一致** = 死路由。

**修复**

```bash
sudo route -n delete -host <VPS_IP>
```

删完立刻全网恢复。坑 1 的永久规则继续工作，不影响。

**预防原则**
临时 `sudo route add` 用完即清，永远不要长期保留手工静态路由。永久解决靠 Shadowrocket 规则。

---

### 坑 3：Shadowrocket 显示节点超时但实际能用

**现象**
节点列表里 VPS 节点旁边显示"超时"或异常高延迟，但实际刷网页 / 跑 Claude Code 完全正常。

**根因**
延迟测试是对一个测试 URL 发 HTTP HEAD 请求，默认 URL 可能：
- 在该节点线路上抖动 / 解析慢
- 被中间设备干扰 SNI / TLS 探测

但你日常的真实业务流量走别的域名，不受影响。

**判断**
浏览器实际访问 google / github 流畅 = 节点是好的，超时数字是噪音。

**优化（可选）**
Shadowrocket → 设置 → 测试 URL，改成：

```
http://cp.cloudflare.com/generate_204
```

或

```
http://www.google.com/generate_204
```

204 端点全球部署最稳，测出来更贴近真实体感。

**核心心态**
这个延迟数字反映"对某个特定 URL 的全链路时间"，不等于实际带宽和体感。真要看性能跑 `iperf3` 或 fast.com，不要盯着列表数字焦虑。

### 计费 / 限流量代理的流量管理（2026-06-24 实测）

用**有流量配额**的代理（如别人给的 100GB 套餐）时，流量消耗快得吓人，先别慌着以为是 coding 费——**用 `nettop -P -L 1` 抓大户，结论往往反直觉**：

| 进程 | 实测累计 | 说明 |
|---|---|---|
| **Google Chrome** | **≈ 5.85 GB** | 🔴 真凶——浏览器视频 / 图片 / 标签页 |
| Codex | ≈ 0.6 MB | 🟢 coding 几乎不吃流量 |
| Claude Code（node） | ≈ 3 MB | 🟢 同上，可忽略 |

**关键：coding（Codex/Claude 的 API 来回）是纯文本，几 MB 而已；吃流量的是浏览器（尤其国外视频，一小时几个 GB）。**`npm/pip/docker pull/git clone` 大依赖也吃，但日常 coding 不碰就没事。

**省流量（按效果排序）**：
1. **Shadowrocket 用「规则 / 分流」模式，别用全局** —— 国内站（B站/淘宝/百度/网盘）直连不计费，只有被墙的站走代理。验证生效：`curl http://cip.cc` 显示**自己的国内电信 IP**（而非代理出口 IP）= 分流成功。**这招省一大半。**
2. **国外视频别走计费代理**（YouTube/Netflix/X 视频是黑洞）；coding + 国外网页随便用。
3. **关后台同步**：百度网盘 / iCloud 照片 / App 自动更新，计费线上全停。

**根本提醒**：100GB 对重度用户（历史 ≈ 19 GB/天）就是太小，再省也撑不久——小配额扛不住重度用法 + 分享，这是套餐错配，不是用法问题。

---

## 运维命令速查

### 状态查看

```bash
# 服务状态（最常用）
ssh root@<VPS_IP> 'systemctl status sing-box --no-pager | head -15'

# 实时日志（看连接 / 握手错误）
ssh root@<VPS_IP> 'journalctl -u sing-box -f'

# 最近 100 行日志（不实时）
ssh root@<VPS_IP> 'journalctl -u sing-box -n 100 --no-pager'

# 端口监听确认
ssh root@<VPS_IP> 'ss -tlnp | grep :443; ss -ulnp | grep :443'

# 当前活跃连接数
ssh root@<VPS_IP> 'ss -tn state established | wc -l'

# 流量统计（自上次重启）
ssh root@<VPS_IP> 'ip -s link show eth0 | grep -A1 "RX:\|TX:"'
```

### 控制 sing-box

```bash
# 重启
ssh root@<VPS_IP> 'systemctl restart sing-box'

# 校验配置（改动后必跑！否则启动失败）
ssh root@<VPS_IP> 'sing-box check -c /etc/sing-box/config.json'

# 启停
ssh root@<VPS_IP> 'systemctl stop sing-box'
ssh root@<VPS_IP> 'systemctl start sing-box'

# 查询版本
ssh root@<VPS_IP> 'sing-box version'

# 升级到最新版
ssh root@<VPS_IP> 'apt-get update && apt-get install --only-upgrade -y sing-box && systemctl restart sing-box'
```

### 安全运维

```bash
# fail2ban 状态（看封禁了多少 IP）
ssh root@<VPS_IP> 'fail2ban-client status sshd'

# 解封某个被误封的 IP
ssh root@<VPS_IP> 'fail2ban-client set sshd unbanip <IP>'

# 看 SSH 登录历史（仅成功）
ssh root@<VPS_IP> 'last -n 20'

# 看 SSH 失败尝试（暴破）
ssh root@<VPS_IP> 'lastb -n 20'

# UFW 规则
ssh root@<VPS_IP> 'ufw status numbered'
```

### 性能 & 资源

```bash
# 实时资源监控
ssh root@<VPS_IP> 'btop'

# CPU / 内存 / 磁盘快照
ssh root@<VPS_IP> 'free -h; df -h; uptime'

# 内核拥塞算法（应该是 bbr）
ssh root@<VPS_IP> 'sysctl net.ipv4.tcp_congestion_control'

# 测 VPS 出口速度（需要 iperf3 服务器）
ssh root@<VPS_IP> 'apt install -y iperf3 && iperf3 -c speedtest.serverius.net -p 5002'
```

### 备份 & 数据

```bash
# 拉回 sing-box 配置
scp root@<VPS_IP>:/etc/sing-box/config.json ~/vps-backup/singbox-$(date +%F).json

# 拉回完整 /etc/sing-box（含证书）
rsync -avz root@<VPS_IP>:/etc/sing-box/ ~/vps-backup/sing-box-$(date +%F)/

# 推回配置（修改后）
scp ~/vps-backup/singbox-modified.json root@<VPS_IP>:/etc/sing-box/config.json
ssh root@<VPS_IP> 'sing-box check -c /etc/sing-box/config.json && systemctl restart sing-box'
```

---

## 故障排查决策树

**症状：浏览器打不开网页 / Claude Code 失败 / 任何代理流量异常**

按以下顺序排查，每一步都有明确的判断信号：

### Step 1：客户端 Mac 路由层

```bash
ifconfig en0 | grep "inet "    # 记下当前网段
route -n get <VPS_IP>          # 看 interface 和 gateway
```

| 判断 | 含义 | 处理 |
|---|---|---|
| `interface: utun*` | [坑 1：fake-ip 劫持](#坑-1新-vps-ip-第一次连接被劫持) | 检查 Shadowrocket 是否有 `DST-PORT,22,DIRECT` 规则 |
| `interface: en0`，但 gateway 网段 ≠ 本机 en0 网段 | [坑 2：死路由](#坑-2换-wifi-后全网瘫痪死路由) | `sudo route -n delete -host <VPS_IP>` |
| `interface: en0`，gateway 在同一网段 | 路由正常 | 进 Step 2 |

### Step 2：VPS 网络可达性

```bash
ping -c 3 <VPS_IP>
nc -zv <VPS_IP> 443
```

| 判断 | 含义 | 处理 |
|---|---|---|
| 全部超时 | VPS 宕了 / IP 被墙 | 登 VirtFusion 面板看 VPS 状态；如状态正常 → IP 被封，重装 / 换 IP |
| ping 通但 nc 443 不通 | VPS 在线但 sing-box 没监听 | 进 Step 3 |
| 都通 | 网络层 OK | 进 Step 3 |

> ⚠️ **裸连（ping/nc）都通、但代理「间歇性」超时、且换 iPhone 热点就正常** → 不是 IP/服务端问题，是家宽国际线路时段抖动，见[已知问题](#已知问题实战记录)，**别反射性换 IP**。

### Step 3：服务端 sing-box 状态

```bash
ssh root@<VPS_IP> 'systemctl is-active sing-box; ss -tlnp | grep :443; ss -ulnp | grep :443'
```

| 判断 | 含义 | 处理 |
|---|---|---|
| `inactive` / `failed` | 服务挂了 | `journalctl -u sing-box -n 50` 看错误，多半配置错了 |
| `active` 但 443 没监听 | 启动了但端口没起来 | 看日志，常见是证书路径错或端口被占 |
| `active` + 两个 443 都在监听 | 服务端 OK | 进 Step 4 |

### Step 4：协议层验证

切换 Shadowrocket 节点：`VPS-Reality` ↔ `VPS-Hy2`，看是哪个协议挂了。

| 判断 | 含义 | 处理 |
|---|---|---|
| 仅 VLESS-Reality 挂 | Reality 握手 / SNI 问题 | 看 sing-box 日志找 reality handshake 错误 |
| 仅 Hysteria2 挂 | UDP 被中间网络 QoS / 证书错 | 检查自签证书路径，或暂用 VLESS |
| 都挂 | 客户端订阅链接错或密钥不匹配 | 重新扫码导入 |
| 都通但慢 | 进 Step 5 |

### Step 5：性能层（连接通但速度差）

```bash
mtr -r -c 10 <VPS_IP>          # 看哪一跳掉包
ssh root@<VPS_IP> 'btop'        # VPS 自身负载
fast.com 在浏览器测速           # 实际带宽
```

参考[何时换供应商](#何时换供应商不是何时换协议)的症状对照表。

### Step 6：节点显示超时但实际能用

不是真正的故障，是测试 URL 噪音 → [坑 3](#坑-3shadowrocket-显示节点超时但实际能用)。**不用管。**

---

## 已知问题（实战记录）

> 这一节记录**已确诊、暂未根治**的问题，避免下次重复排查走弯路。
> 与[客户端踩坑](#客户端踩坑shadowrocket-on-mac--重点)的区别：那些是 Shadowrocket / Mac 本地配置问题，有明确永久解；这里是**物理线路层**问题，受制于运营商和机房，只能缓解或换线路。

### 问题 1：家里电信线路丢包 — 间歇超时 / 国外 App 极慢（iPhone 热点正常）

**确诊日期**：2026-06-19

**现象**
- 用 iPhone 热点（移动网络）：代理一切正常
- 用家里 WiFi（上海电信宽带）：所有代理流量**间歇性**超时，网页全打不开
- **或**：能连但**极慢**——X / YouTube 等图片视频多的 App 卡成幻灯片（实测 X App 仅 ~130 KB/s），换热点立刻就快
- 过一会儿 / 重连一下又恢复，时好时坏

**关键：这不是「IP 被封」**（最容易误判、最浪费时间的弯路）

在家里 WiFi 上、**彻底关闭 Shadowrocket** 后跑裸连测试，结果全通：

| 测试 | 结果 | 说明 |
|---|---|---|
| `ping <VPS_IP>` | 0% 丢包，~180ms 稳定 | IP 可达 |
| `nc -vz <VPS_IP> 443` | succeeded | Reality 端口裸连通 |
| `nc -vz <VPS_IP> 22` | succeeded | SSH 端口通 |
| `nc -vz <VPS_IP> 80` | Connection refused | 收到 RST = 包**到达了服务器**被拒绝 |
| SSH 完整握手（KEX 大包） | 通过 | 排除 MTU 问题 |

IP 全端口可达 + 服务端长期 0 报错 → **IP 没被封、不是 MTU、服务端无辜**。

**真正的根因**
上海电信走 **CMI / AS58807 普通线路（不是 CN2 GIA）**，国际段在某些时段**抖动 / 丢包**，会**打断已经建立的 Reality(TCP) 长连接**，而客户端没及时重连 → 表现为「全部超时」；但**新建连接是好的**（所以裸连测试全通）。iPhone 热点走**移动**的另一条国际路径，不受这条电信线路影响 → 热点一直正常。

**次要因素**：家里是**双重 NAT**（自己的路由器 `10.0.0.1` → 上游还有一层 `192.168.71.1`），会放大不稳定，但不是主因（大包能过、TCP 握手正常）。

**「极慢」的量化证据**（2026-06-19 服务器侧 `ss -ti` 实测家宽 54 条 Reality 连接）：RTT ~165ms、**抖动 rttvar 高达 63ms**、**有重传（个别连接重传 80+ 次）**、**拥塞窗口 cwnd 被压到只剩 3~17 个包**。TCP 每遇丢包就砍速 → 单流吞吐 ≈ cwnd×MSS÷RTT ≈ 60 KB/s，正好凑成观测到的 130 KB/s。**这不是 VPS 慢（60Mbps 远没跑满），是 TCP 在丢包线上崩了。**

**怎么快速确认（复用排查法）**
1. 把 Mac 切到家里 WiFi
2. **彻底关闭 Shadowrocket**（否则 443 会被 fake-ip 假装连上，测了白测）
3. 跑 `~/vps-home-test.sh`（已存在本地家目录的诊断脚本），看裸连是否全通
   - **全通** = 线路抖动（本问题），**不要换 IP**
   - **ping / TCP 全超时** = 真·IP 被墙，那才考虑换 IP
4. 注：代理开着时，端口 22 走 `DST-PORT,22,DIRECT` 规则可裸连，是唯一不受 fake-ip 干扰的可达性探针

**处理（按性价比排序）**
1. **卡死时 5 秒自救**：Shadowrocket 切一下节点 / 关开开关，强制重连（已验证有效——本质就是新建连接绕开那条卡死的旧连接）
2. **提速 / 降低复发（已验证有效）**：家里固定用 **Hysteria2 + Brutal** —— QUIC 抗丢包，Brutal 拥塞控制**无视丢包、按设定带宽硬冲**。仓库已生成 `QR-Hysteria2-Brutal.png`（链接含 `downmbps=30&upmbps=10`）；扫码后**务必确认节点里下载/上传带宽 = 30/10，空的就手填**（`upmbps/downmbps` 是 Hy1 写法，Shadowrocket 对 Hy2 链接不一定读，这步才真正开 Brutal）。2026-06-19 实测：Reality 130 KB/s → 切 Hy2-Brutal 后明显提速；发飘就把下载带宽下调到 15~20。**注意**双 NAT 对 UDP 偶尔不友好，Hy2 若反而更差再切回 Reality
3. **治本**：换一条对电信/联通友好的线路（CN2 GIA / 香港 CMI / IEPL）。**换 IP 无用** —— 新 IP 还是走同一条电信 CMI 路，问题原样复发

**踩坑教训**
「热点行、家里超时」第一反应**千万不要**是「IP 被封了，换 IP / 重装」。先做裸连测试，区分**线路抖动**和 **IP 黑洞**——两者表象一样，处理完全相反。这次若直接换 IP，会白折腾一遍且问题照旧。

---

### 问题 2：极络云上游限速到 ~8 Mbps — 持续几天变慢 / 超时（分享节点给多人之后）

**确诊日期**：2026-06-24

**现象**
- 最近几天**持续**慢、一直超时（不是问题 1 那种时段性抖动，是**稳定地**慢好几天）
- 时间线关键：**把节点分享给 1-4 个人之后开始烂**
- 面板（VirtFusion）显示一切正常：入境/出境速度 60 Mbps、本月流量只用了 33%（345/1024 GB）

**关键：不是配额超额、不是协议、不是客户端**（逐个实测排除）

在 **VPS 本机**用 Ookla / curl 裸测国际出口（完全不经过 Shadowrocket / 协议 / 中国线路）：

| 测试 | 结果 | 说明 |
|---|---|---|
| `speedtest-cli`（Ookla） | 下载 7-9 / 上传 3-8 Mbps | 买的是 60M，**只给 ~8M** |
| 单流 vs 6 并发下载 | 各 ~9M / 聚合仍 8.4M | 加并发不涨 = **总量被焊死（policer 指纹）** |
| 拉 Cloudflare / Hetzner / Cachefly | 三大洲三源全卡 ~8M | 与中国线路无关，是 VPS 自己的出口 |
| `ping 1.1.1.1`（50 包） | 0% 丢包、1ms、**0 重传** | 干净限速，不是拥塞 / 丢包 |
| `tc` / `iptables` / `nft` | 全空，CPU steal=0 | 限速**不在 VM 里**，在宿主机 / 上游 |
| 重启 VPS | 无效，依旧 ~8M | 排除临时风控 / 清洗状态 |

VPS 自己裸连美欧都只有 8M + 6 并发被干净均分 + 0 丢包 0 重传 → **极络云在上游挂了个 ~8M 限速器（token-bucket policer），与面板的 60M 不符。客户端 / 协议 / 重启都改不了。**

**真正的根因**
极络云对这台机的出口做了 **~7-9 Mbps 限速**，藏在宿主机 / 上游（VM 内部 `tc/iptables/nft` 看不到）。**疑似触发扳机 = 分享节点给 1-4 人 + Hysteria2 Brutal（下行 30M）硬冲** → 多客户端无视拥塞猛灌，在机房自动监控眼里像滥用 / DDoS 流量 → 触发 **fair-use 自动限速**。一线客服否认「限速过」（自动策略他查不到、不认）。

**叠加问题：下载崩成 240 Kbps（= 问题 1 的 CMI 回程丢包）**
客户端 fast.com 实测**上传 8-16M 正常、下载只剩 240 Kbps** 的「劈叉」：去程（中国→VPS）干净，**回程（VPS→中国）严重丢包**（就是问题 1 的 CMI 抖动）。所以下载方向**连吃两刀**：先被限速压到 7M，再被 CMI 回程丢包打崩到 240K。

**协议纠错（重要）**
丢包线上 **必须用 Hysteria2，不能用 VLESS-Reality**：

| 协议 | 客户端 fast.com 下载 | 原因 |
|---|---|---|
| VLESS-Reality（TCP） | **240 Kbps** | TCP 一丢包 cwnd 崩 |
| Hysteria2（UDP，Brutal 30/10） | **6.1 Mbps** | UDP 抗丢包，硬扛回限速天花板 |

**Brutal 带宽怎么设（2026-06-24 实测纠错，推翻早先「贴限速设 8/7」的错误建议）**：这条线是 **限速 8M + CMI 丢包** 叠加，Brutal 带宽要 **设得高于真实限速**——实测 **下行 30 / 上行 10** 好用，**别贴着限速设 8/7**。
- Brutal 的带宽数字 = 发包节奏。设 8 = 刚好 8M、**没有余量补丢包** → 遇 CMI 丢包就卡住等重传 → 延迟飙高 → **Codex / Claude 这类延迟敏感的 API 工具大批超时、直接跑不动**（用户实测：8/7 时 Codex/Claude 不能运行，换回 30/10 即恢复）。
- 设 30 = 发包激进、**快速重传打穿丢包** → 小请求秒发秒补 → API 稳定。吞吐量两种设法都仍被限速卡 ~8M（没变），**但 30 让那 8M「低延迟、连接稳」，8 让它「高延迟、连接断」**。
- 代价：30 更「冲」，**分享给多人时更易招 fair-use 限速**；**单人用 30/10，多人共享才需克制**。

**叠加的客户端坑：`default-with-tailscale.conf`**
排查中途用户换了 WiFi（en0 `10.0.0.x`→`192.168.50.x`），且当时激活的是 `default-with-tailscale.conf`：
- SSH:22 报 `kex_exchange_identification: Connection closed`、路由走 utun5；`curl` 建连 5ms（fake-ip 假应答）后 TLS `SSL_ERROR_SYSCALL`
- 表现为「浏览器能用、命令行 / SSH 全超时」= 这个配置**缺 `DST-PORT,22,DIRECT` 规则 + 分叉路由**（浏览器走活路、CLI 走死路 / Tailscale 断跳）
- **解：切回 `default.conf`**（带永久规则、不绕 Tailscale），SSH 立刻通

**分诊铁律（复用，省一整轮折腾）**
1. 先**关开 Shadowrocket** 重连 —— 解决 9 成「突然超时」（换 WiFi 后隧道没重连）
2. 还慢 → 浏览器 **fast.com** 看数：**慢但通 = 供应商限速**；**断 / 超时 = 客户端隧道**
3. VPS 本身有没有被限速 → SSH 进去跑 **Ookla**（注意：CLI `curl` 测下载不准，fake-ip 会假应答崩，**只有浏览器 fast.com 和服务器 Ookla 可信**）
4. **协议是用户最爱碰、却最不可能出问题的那层** —— 这次三次怀疑协议，三次真凶都在别处（供应商限速 / 换 WiFi 隧道断 / tailscale 配置分叉）

**处理（按性价比排序）**
1. **眼下能用**：切 Hy2 **Brutal（下行 30 / 上行 10）**，下载从 240K 回到 6M，且 Codex / Claude 稳定可跑（设 8/7 会因没余量补丢包让 API 工具超时）
2. **求解限速**：拿「VPS 本机 Ookla 8M」铁证开工单，用 **fair-use 话术**（「我分享后流量上去被限速，已降低用量，能否解除 / 重置」），别问「你是不是限速了」（客服只会否认）
3. **治本**：换一台**香港 CMI / CN2、大带宽、不限速**的机 —— 这台 LA + CMI + 限速 7M 已集齐「限速 + 丢包 + 带宽小」三宗罪

**共享冲突（根本矛盾）**
这台**被限速到 7M** 的小机**扛不起多人共享**：总量 7M 被分摊（2 人各 3.5M、4 人各 1.5M）+ 多客户端 Hy2 硬冲再招限速。**协议分流也救不了**（VLESS / Hy2 跑同一台、同一限速器，总和还是 7M；且把 VLESS 甩给朋友 = 朋友吃 CMI 丢包崩成 240K）。**想分享 = 另开香港 CMI / CN2 大带宽机；这台只能纯自用。**

**踩坑教训**
「持续几天变慢」+「分享之后开始」别当成问题 1 的抖动 —— **先在 VPS 本机跑 Ookla**，一测就知道是不是供应商限速。供应商面板写 60M、实测只给 8M，是**没按约交付**（超售或静默 fair-use 限速）；客服否认不改变 Ookla 的硬数据。**别再在协议 / 二维码 / 客户端上反复折腾，那一层这次完全无辜。**

**对照实验（2026-06-24，一锤定音）**
拿到另一个人的「快」代理做对照——同样**洛杉矶出口**，但快慢天差地别：

| | 极络云（慢） | 对照代理（快） |
|---|---|---|
| 出口城市 | 洛杉矶 | 洛杉矶（一样） |
| 出口 IP | 66.6.56.140 | 192.204.51.118 |
| 骨干网 / 线路 | 小厂 AS963 → **CMI 公网**（AS58807，丢包） | **NTT America AS2914**（一级骨干，回中国优质） |
| 限速 | **被掐 8M** | 无 |

**同城、同样是代理，人家没用任何独门协议，纯粹是「优质线路 NTT + 不限速」→ 快。** 这是整个排查的对照实验：**慢的根因 = 线路（CMI 丢包）+ 限速（8M），不是协议。**

**怎么自己拿到这种快**：`NTT (AS2914) 不是能勾选的套餐`，是机房接入的上游骨干。想自己复刻 = **买一台机房走 CN2 GIA / NTT / 香港 CMI 优质线路、且不超售不限速的 VPS**，继续跑自己的 sing-box。认**线路等级**，不认具体 AS 号（上海电信用户 **CN2 GIA** 可能比 NTT 更对口）。

---

## 备份与密钥轮换

### 配置备份（建议每月）

`setup-vps.sh` 在每次部署后会自动拉回 `singbox-config.json` 到本地。但日常使用过程中如果你手动改过远端配置（比如加了新的 outbound 路由），需要单独备份：

```bash
# 一次性备份
mkdir -p ~/vps-backup
scp root@<VPS_IP>:/etc/sing-box/config.json ~/vps-backup/singbox-$(date +%F).json

# 长期方案：crontab 每月备份一次
( crontab -l 2>/dev/null ; echo "0 3 1 * * scp -q root@<VPS_IP>:/etc/sing-box/config.json ~/vps-backup/singbox-\$(date +\%F).json" ) | crontab -
```

### 密钥轮换（建议每年）

长期使用同一组密钥风险变高 —— 万一哪台设备上的 Shadowrocket 配置泄露了，相当于服务端被人白嫖。每年至少轮换一次：

**最简单的方法：直接重装**

```bash
./setup-vps.sh <同一个IP>
```

`setup-vps.sh` 会：
- 重新生成全套密钥（UUID / Reality keypair / short_id / Hy2 密码）
- 覆盖远端 config.json 并重启 sing-box
- 生成新的二维码

旧密钥立刻失效。在 iPhone Shadowrocket 删掉旧节点，扫新二维码导入即可（< 1 分钟）。

**手动轮换（不重装系统）**

```bash
ssh root@<VPS_IP> 'sing-box generate reality-keypair; sing-box generate uuid; openssl rand -hex 4; openssl rand -base64 24 | tr -d =+/'
# 把输出的新值替换到 /etc/sing-box/config.json 的对应字段，然后：
ssh root@<VPS_IP> 'sing-box check -c /etc/sing-box/config.json && systemctl restart sing-box'
```

### 触发立即轮换的事件

只要发生以下任一情况，**立刻** 跑 `./setup-vps.sh <同一个IP>` 强制换密钥：

- 凭证 PNG / TXT 不慎传到了非加密渠道（微信 / 邮件 / 云相册）
- VPS 出现可疑登录记录（看 `journalctl -u ssh` 或 `lastb`）
- 怀疑设备（iPhone / Mac / 移动盘）丢失或被入侵

## 安全考量

### 已经做的

- **SSH 仅密钥登录**（`PasswordAuthentication no`）+ root 也禁密码（`PermitRootLogin prohibit-password`）
- **fail2ban** 自动封禁 5 次失败的 SSH 暴破 IP（封 1 小时）
- **UFW 默认 deny incoming**，只开 22/80/443 TCP + 443 UDP
- **unattended-upgrades** 自动安装 Ubuntu 安全更新
- **Reality 协议本身**：无明文 SNI，握手期间完全伪装成对真实大站的访问，主动探测无效

### 还可以加强（可选）

- **SSH 端口改非 22**：`init.sh` 顶部 `SSH_PORT=22022`，改了之后记得 Shadowrocket 规则也同步改成 `DST-PORT,22022,DIRECT`
- **禁用 ICMP**：让 VPS 对外不可 ping（防扫描），但会牺牲诊断便利性
- **加 wg-easy 等额外 VPN 层**：套娃，单人不需要
- **服务端日志脱敏**：`config.json` 里 `log.level` 设为 `warn`，不记 DNS 查询和连接细节

### 不要做的

- ❌ 装 BBR Plus / 锐速等魔改内核加速 —— 现代 BBR 已足够好，魔改内核反而引入安全洞
- ❌ 装 Web 面板（3x-ui / X-UI）—— 多一个网络接口就多一个攻击面（详见 `pref_cli_over_panel`）
- ❌ 把 sing-box 端口暴露在 80 上做"伪装" —— 80 反而更容易被探测，Reality + 443 已经是最优解
- ❌ 长期保留临时 `sudo route add -host` —— 换 WiFi 必炸（详见[坑 2](#坑-2换-wifi-后全网瘫痪死路由)）

## FAQ

### Q1：脚本中途失败了怎么办？

`setup-vps.sh` 用 `set -euo pipefail`，任何一步失败都会立刻退出并打印行号。常见失败原因和处理：

| 失败位置 | 可能原因 | 处理 |
|---|---|---|
| `[1/6]` 加临时路由 | 没在 Wi-Fi/有线网络（en0 没 IP）| 联网后重跑 |
| `[2/6]` 上传 init.sh | SSH 不通 / 公钥没上传到面板 | 检查面板"SSH 密钥"设置 |
| `[2/6]` init.sh 报错 | apt 镜像源问题 / 系统不是 24.04 | 看输出，多半要换镜像或重建机器 |
| `[3/6]` sing-box 装不上 | sagernet 仓库网络抖动 | 重跑一次（脚本幂等） |
| `[4/6]` 拉回 config 失败 | 远端 sing-box 没启动 | `ssh root@<IP> 'systemctl status sing-box'` |
| `[5/6]` qrcode 报错 | 本地 python qrcode 没装 | `pip3 install 'qrcode[pil]'` 后重跑 |

**幂等性**：脚本设计为可以重复跑同一个 IP，每次都会重新生成密钥并覆盖。所以失败后**直接重跑**即可，不用做"清理"。

### Q2：能不能给同一台 VPS 加多个用户？

可以，但**单人自用没必要**。在 `config.json` 的 `users` 数组里加多个 UUID/密码即可：

```json
"users": [
  {"uuid": "uuid-A", "flow": "xtls-rprx-vision"},
  {"uuid": "uuid-B", "flow": "xtls-rprx-vision"}
]
```

但这会让你失去"密钥即设备"的简单审计模型，且为了防滥用还得做流量统计 → 工程量爆炸 → **想给家人用就直接给同一个 UUID，不要分多账号**。

### Q3：可以换一个域名做伪装吗（不用 microsoft.com）？

可以，改 `config.json` 里的：

```json
"server_name": "你的目标域名",
"handshake": {"server": "你的目标域名", "server_port": 443}
```

但要满足：
- 该域名必须支持 TLS 1.3 + X25519 + GFW 不会拦截访问它
- 在你 VPS 的机房网络下访问该域名延迟低（建议 < 50ms）
- 客户端的 SNI 要同步改

实测 `microsoft.com` / `bing.com` / `azure.com` 都好用。选最像"日常无害大站"的就行。

### Q4：sing-box 升级怎么做？

```bash
ssh root@<VPS_IP> 'apt-get update && apt-get install --only-upgrade -y sing-box && sing-box check -c /etc/sing-box/config.json && systemctl restart sing-box'
```

升级前先 `scp` 拉一份配置备份。sing-box 配置有时会在主版本号变化时不兼容（例如 1.x → 2.x），届时需要看 changelog 调整。

### Q5：能不能加 IPv6 入站？

当前极络云没分配 IPv6（面板里 `IPv6` 字段是 `-`），所以服务端无 v6 地址可监听。

**好消息**：`config.json` 里所有 inbound 都已经写成 `"listen": "::"`（双栈监听，`::` 同时绑定 IPv4 + IPv6）。换到有 IPv6 的机房后**配置完全不用改**，sing-box 会自动接受 v6 入站连接。

唯一要做的是：客户端订阅链接里的 IP 部分换成 v6 地址（写法 `vless://...@[2001:db8::1]:443?...`，IPv6 要用方括号包起来）。

### Q6：分流？让国内网站走直连，国外走代理？

Shadowrocket 默认配置里已经有了 `GeoIP, CN, DIRECT`、`Final, PROXY` 这种规则，国内 IP 走直连，其他全走代理。**不用动**。如果你想精细化（比如指定某些 SaaS 走代理、某些游戏走直连），编辑 `default.conf` 的 `[Rule]` 段，规则越靠上优先级越高。

### Q7：突然某天速度变得很慢，怎么排查？

按这个顺序：

1. **VPS 自身负载**：`ssh root@<VPS_IP> 'btop'` —— CPU/内存爆了？看是不是被 DDoS
2. **VPS 出口带宽**：`ssh root@<VPS_IP> 'iperf3 -c speedtest.serverius.net -p 5002'`，对比 60Mbps 上限
3. **Mac 到 VPS 的路径**：`mtr <VPS_IP>` —— 看是不是某一跳掉包
4. **协议层**：切到另一个协议试试（VLESS↔Hy2），如果切完正常 = 单协议被 QoS
5. **以上都正常但还是慢** = 国内出口 / 机房线路抖动，等几小时或换机房

### Q8：节点列表显示"超时"但实际能用，要管吗？

不用管，是 Shadowrocket 测试 URL 噪音，详见[坑 3](#坑-3shadowrocket-显示节点超时但实际能用)。

## 何时换供应商（不是何时换协议）

出现以下情况之一 → 换机房，**不要**换协议：

| 症状 | 真正原因 | 解法 |
|---|---|---|
| 晚高峰长期跑不到 30 Mbps | 出口带宽被同机柜邻居挤占 / 跨境线路拥塞 | 换 CN2 GIA 或香港 CMI |
| 看 4K YouTube 频繁缓冲 | 跨境路由跳数多 / 单线无优化 | 换三网精品线路 |
| 游戏/视频会议延迟 > 200ms 且抖动 | 物理距离 + 普通 4837/CMI 线路 | 换香港 / 日本机房，距离更近 |
| `ping` 不通但 VPS 面板状态正常 | IP 被墙（特征封锁，不是 GFW 探测）| 换 IP（同一供应商）；多次中招直接换供应商 |
| 热点正常、家里宽带间歇性全超时 | 家宽国际线路时段抖动/丢包（**非** IP 封锁）| 先裸连测试确认（见[已知问题](#已知问题实战记录)）；频繁则换 CN2 GIA / 香港 CMI |
| sing-box 流量正常但 SSH 卡顿 | 仅 ICMP/SSH 被 QoS，业务不受影响 | 不必换，能忍就忍 |

### 推荐供应商（按优先级）

1. **BandwagonHost CN2 GIA** — 老牌稳定，CN2 GIA 是消费级最强国际线路，价格高但物有所值
2. **香港 CMI（如 GreenCloud / RackNerd 香港节点）** — 物理距离最近，延迟通常 30-50ms，缺点是带宽上限通常较低（100-300Mbps）
3. **日本 IIJ / NTT 软银** — 速度仅次于香港，价格更友好
4. **新加坡 / 美西** — 当前所在，备用方案

### 核心原则

> 协议层（VLESS Reality + Hy2）已经是 2026 年抗审查的最优解。
> **瓶颈永远在线路和带宽，不在协议**。
>
> 不要因为速度问题去折腾换协议、改参数、装魔改加速器 —— 那都是噪音，唯一有效的优化是换更好的机房。

---

## 完整说明（深度参考）

[`SOP-下次重装直接照做.md`](./SOP-下次重装直接照做.md) 是更细的手动步骤参考，包含：

- §0 方案总览（选型理由的更早版本）
- §2 重装流程（手动版本，可不靠 setup-vps.sh 全程手敲）
- §3 关键技术参数（sing-box config 详解）
- §4 踩过的坑（6 个，含死路由 / 节点延迟噪音）
- §5 运维命令速查（与本 README 略有重叠，更全）
- §7 一键脚本 = 这些命令的合并

README 是日常入口 + 故障排查地图；SOP 是底层参考。两份配合用。

---

*本文档由实战经验逐步积累；最近一次更新 2026-06-19。*
*下次踩到新坑请同步更新本文档的「客户端踩坑」「已知问题」或「FAQ」章节。*
