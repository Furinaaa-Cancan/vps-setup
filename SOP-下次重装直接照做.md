# VPS 自建科学上网 SOP

> 完整跑通的方案 · 2026-05-08
> 下次重装：**面板创建 VPS → 拿到 IP → `./setup-vps.sh <IP>`** → 全程 ~5 分钟

## ⚡ TL;DR（下次只需要这一条命令）

```bash
cd /Volumes/Seagate/VPS安装
./setup-vps.sh 1.2.3.4    # 把 1.2.3.4 换成你新 VPS 的 IP
```

脚本会自动完成：临时绕路 → 系统初始化 → 装 sing-box → 生成全新密钥 → 写配置启动 → 拉回备份 → 生成二维码 → 打开 → 输出凭证文件。

iPhone Shadowrocket 扫码 → 完成。

下面是完整流程详解（万一脚本出错或要改方案时翻阅）。

---

---

## 0. 方案总览

| 层 | 选型 | 理由 |
|---|---|---|
| 供应商 | 极络云（VirtFusion 面板） | 现有，将就用；速度不满意时换 BandwagonHost CN2 GIA / 香港 CMI |
| 系统 | Ubuntu 24.04 LTS Minimal | LTS 到 2029，资源占用低 |
| 代理核心 | **sing-box**（不用 3x-ui 面板） | 单二进制 + 单 JSON 配置，无 Web 面板暴露 |
| 主协议 | **VLESS + Reality + xtls-rprx-vision**（TCP 443） | 抗 GFW 主动探测最强 |
| 备协议 | **Hysteria2**（UDP 443） | 高丢包链路上速度更快 |
| 客户端 | Shadowrocket（iOS / Mac） | 原生支持上述两种协议 |
| 加密层 | TLS 1.3 via Reality（伪装 microsoft.com） | 无需域名、无需证书申请 |

**性能上限**：当前 VPS 60 Mbps 带宽 + 美西 4837/CMI 普通线路。算法已最优，速度不满意只能换机房。

---

## 1. 一次性准备（已经做过的，下次不用重做）

- [x] 本地 Mac 生成 SSH 密钥 `~/.ssh/id_ed25519`
- [x] 公钥上传到 VirtFusion「SSH 密钥」管理（`mac-local` / `mac-key`）
- [x] Shadowrocket 安装并购买（iOS + Mac）
- [x] **Shadowrocket 永久规则添加**（2026-05-09 完成验证）：在 `default.conf` 的 `[Rule]` 段顶部加：
  ```
  DST-PORT,22,DIRECT
  ```
  单条规则就够用，覆盖任何新 VPS IP，不需要 IP-CIDR。

---

## 2. 重装流程（每次执行）

### Step 1 · 面板创建 VPS（手动，2 分钟）

VirtFusion 面板 → 创建服务器，按下表填：

| 字段 | 值 |
|---|---|
| 名称 | 任意（如 `vps-la-01`） |
| 主机名 | 留空 |
| 时区 | Asia/Shanghai (UTC+8) |
| 操作系统 | Ubuntu 24.04 LTS Minimal |
| 交换空间 | 1 GB |
| SSH 密钥 | 全部勾选 |

创建完成后**记下 IP 地址**。

### Step 2 · 加直连路由（绕开 Shadowrocket，30 秒）

⚠️ 如果还没加 Shadowrocket 永久规则，每次新 IP 必须临时加路由，否则 SSH 连不上：

```bash
sudo route -n add -host <新IP> $(ipconfig getoption en0 router)
```

> 验证：`route -n get <新IP>` 应该显示 `interface: en0`，不是 utun*

### Step 3 · 上传初始化脚本并执行（4 分钟）

```bash
cd /Volumes/Seagate/VPS安装
scp init.sh root@<新IP>:/root/
ssh root@<新IP> 'INSTALL_3XUI=0 bash /root/init.sh'
```

`init.sh` 自动完成：系统更新、BBR、UFW（22/80/443 tcp + 443 udp）、
fail2ban、自动安全更新、SSH 加固（密钥登录、禁密码）。

### Step 4 · 安装 sing-box + 部署配置（3 分钟）

```bash
# 上传配置（需要先把 IP 改对，详见下一节）
scp singbox-config.json root@<新IP>:/etc/sing-box/config.json
scp install-singbox.sh root@<新IP>:/root/
ssh root@<新IP> 'bash /root/install-singbox.sh'
```

或者一条龙脚本（推荐做成 `setup-vps.sh`，下面附）。

### Step 5 · 导入客户端（2 分钟）

iPhone Shadowrocket → 扫 `QR-VLESS-Reality.png` 和 `QR-Hysteria2.png`。
Mac 同步（同 iCloud）即可。

### Step 6 · 测试

- 切到 **VPS-Reality**，访问 google.com → 通就成功
- 切到 **VPS-Hy2**，fast.com 测速对比 → 哪个快用哪个

---

## 3. 关键技术参数

### sing-box 配置文件（`/etc/sing-box/config.json`）

两个入站：
1. **vless-reality** on `:::443` (TCP)
   - flow: `xtls-rprx-vision`
   - reality.handshake: `www.microsoft.com:443`
   - reality.server_name: `www.microsoft.com`

2. **hy2** on `:::443` (UDP)
   - masquerade: `https://bing.com`
   - tls 自签证书 `/etc/sing-box/cert/{cert,key}.pem`

完整配置见 `singbox-config.json`。

### 当前服务器实例（66.6.56.53）凭证

存储位置：`凭证-请立即保存到密码管理器.txt`（**用完删除**，已存密码管理器）。

下次新装 VPS：所有 UUID / Reality 密钥对 / 短 ID / Hy2 密码**全部重新生成**，不要复用旧的。

生成命令（在 VPS 上）：
```bash
sing-box generate reality-keypair
sing-box generate uuid
openssl rand -hex 4              # short_id
openssl rand -base64 24 | tr -d '=+/'   # hy2 password
```

---

## 4. 踩过的坑（下次避免）

### 坑 1 · Shadowrocket 劫持 VPS IP

**现象**：ping 通、TCP 22 通，但 SSH banner 超时。
**根因**：Shadowrocket 在 utun5 上做 fake-ip 劫持，TCP 握手是它假装应答。
**判断**：`route -n get <IP>` 看 interface，是 `utun*` 就是被劫持。
**临时解**：`sudo route -n add -host <IP> <真实网关>`
**永久解**：Shadowrocket 规则加 `DST-PORT,22,DIRECT` 和 IP 段 DIRECT。

### 坑 2 · 长命令粘贴换行被拆

**现象**：`bash <(curl -Ls https://raw.githubusercontent.co` ↵ `m/...)` 报语法错误。
**根因**：粘贴时 URL 中间被换行符切了，bash 当成两条命令。
**解法**：粘贴后按 End/Ctrl+E 跳行尾确认完整再回车；或者先 `curl -o /tmp/x.sh` 再 `bash /tmp/x.sh`。

### 坑 3 · 浏览器访问不了 panel（自签证书 / IP 证书）

**现象**：Chrome 报 `ERR_CERT_COMMON_NAME_INVALID`。
**解法**：Chrome 警告页面盲打 `thisisunsafe`（不会显示），自动放行。
**或**：用 SSH 隧道转发到 localhost：
```bash
ssh -fN -L <端口>:127.0.0.1:<端口> root@<IP>
```
然后访问 `https://localhost:<端口>/...`。

### 坑 4 · 选了 3x-ui 面板带来不必要复杂度

**结论**：自用单人场景，纯 sing-box CLI 比 3x-ui 简单太多。**面板适合多人/分销，自用不需要**。
本次已弃用 3x-ui，全程命令行。

### 坑 5 · 换 WiFi 后死路由全网瘫痪（2026-05-09 实战）

**现象**：所有网页 ERR_TUNNEL_CONNECTION_FAILED；`ping VPS` 报 `Network is unreachable`；`nc/ssh VPS` 报 `Can't assign requested address`。

**根因**：`setup-vps.sh` 部署时加的临时路由 `sudo route add -host <VPS_IP> <旧网关>` **脚本结束未清**。换 WiFi 后旧网关失效，这条静态路由变成死路由 —— 不只是 SSH，**Shadowrocket 通过 TUN 发往 VPS:443 的代理流量也撞死路由**，整个代理瘫痪。

**判断信号**（一眼识别）：
```bash
ifconfig en0 | grep "inet "    # 看本机网段（如 10.42.x.x）
route -n get <VPS_IP>          # 看 gateway（如 192.168.5.1）
```
两者**不在同一网段** = 死路由。

**修复**：
```bash
sudo route -n delete -host <VPS_IP>
```

**已修复（2026-05-10）**：`setup-vps.sh` 第 1 步加了 `trap cleanup_route EXIT`，无论成败都自动清掉临时路由，永久规则（Shadowrocket `DST-PORT,22,DIRECT`）兜底。

### 坑 6 · Shadowrocket 节点延迟显示超时但实际能用

**现象**：节点列表里某节点显示"超时"或异常高延迟，但浏览器实际访问完全流畅。

**根因**：默认延迟测试是对一个固定 URL 发 HTTP HEAD，该 URL 在某节点线路上抖动 / SNI 被探测干扰；但你日常业务流量走别的域名，不受影响。

**判断**：实际访问 google/github 流畅 = 节点是好的，超时数字是噪音。

**优化（可选）**：Shadowrocket → 设置 → 测试 URL 改为：
```
http://cp.cloudflare.com/generate_204
```

**心态**：不要被列表数字焦虑，盯实际体感。

---

## 5. 运维命令速查

```bash
# 服务状态
ssh root@<IP> 'systemctl status sing-box'

# 实时日志
ssh root@<IP> 'journalctl -u sing-box -f'

# 重启
ssh root@<IP> 'systemctl restart sing-box'

# 校验配置（修改后必跑）
ssh root@<IP> 'sing-box check -c /etc/sing-box/config.json'

# 备份配置（建议每月）
scp root@<IP>:/etc/sing-box/config.json \
    ~/vps-backup/singbox-$(date +%F).json

# 看连接数 / 流量
ssh root@<IP> 'ss -tunap | grep sing-box | wc -l'
ssh root@<IP> 'btop'

# 查看 fail2ban 拦截
ssh root@<IP> 'fail2ban-client status sshd'
```

---

## 6. 工程文件清单

`/Volumes/Seagate/VPS安装/` 目录：

| 文件 | 用途 | 是否敏感 |
|---|---|---|
| `init.sh` | 系统层初始化（BBR/UFW/fail2ban/SSH） | 否 |
| `singbox-config.json` | sing-box 服务端配置（含密钥） | **是** |
| `QR-VLESS-Reality.png` | 主线路二维码 | **是** |
| `QR-Hysteria2.png` | 备用线路二维码 | **是** |
| `凭证-请立即保存到密码管理器.txt` | 完整凭证文档 | **是** |
| `VPS安装手册.tex` / `.pdf` | LaTeX 完整手册（带 3x-ui 流程，已过时） | 否 |
| `SOP-下次重装直接照做.md` | **本文档** | 否 |

**敏感文件管理**：保存到 1Password 后，本地建议存到加密盘（这个 Seagate 移动盘最好开 FileVault），或者下次重装前 `srm -v`（安全删除）。

---

## 7. 下次完整命令序列（复制即用）

假设新 VPS IP 是 `<NEW_IP>`，本地已在 `/Volumes/Seagate/VPS安装/`：

```bash
# 1. 临时绕过 Shadowrocket
sudo route -n add -host <NEW_IP> $(ipconfig getoption en0 router)

# 2. 系统初始化
scp init.sh root@<NEW_IP>:/root/
ssh root@<NEW_IP> 'INSTALL_3XUI=0 bash /root/init.sh'

# 3. 安装 sing-box（在线安装官方版）
ssh root@<NEW_IP> 'bash -c "
  curl -fsSL https://sing-box.app/gpg.key -o /etc/apt/keyrings/sagernet.asc
  chmod a+r /etc/apt/keyrings/sagernet.asc
  echo \"deb [arch=\$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/sagernet.asc] https://deb.sagernet.org/ * *\" > /etc/apt/sources.list.d/sagernet.list
  apt-get update -qq && apt-get install -y sing-box
"'

# 4. 生成新凭证（每次必换）
ssh root@<NEW_IP> 'sing-box generate reality-keypair; sing-box generate uuid; echo "short_id: $(openssl rand -hex 4)"; echo "hy2_pwd: $(openssl rand -base64 24 | tr -d =+/)"'
# 把输出复制下来，替换到 singbox-config.json 里对应位置

# 5. 上传配置
# （手动编辑 singbox-config.json，把 IP/UUID/Reality key/short_id/hy2_pwd 改对）
scp singbox-config.json root@<NEW_IP>:/etc/sing-box/config.json

# 6. Hy2 自签证书 + 启动
ssh root@<NEW_IP> 'mkdir -p /etc/sing-box/cert
  openssl ecparam -genkey -name prime256v1 -out /etc/sing-box/cert/key.pem 2>/dev/null
  openssl req -new -x509 -days 3650 -key /etc/sing-box/cert/key.pem -out /etc/sing-box/cert/cert.pem -subj "/CN=bing.com" 2>/dev/null
  chmod 600 /etc/sing-box/cert/*.pem
  sing-box check -c /etc/sing-box/config.json
  systemctl enable sing-box --now
  ss -tlnp | grep 443; ss -ulnp | grep 443'

# 7. 重新生成二维码（本地）
python3 -c "
import qrcode
URLs = {
  'QR-VLESS-Reality.png': 'vless://<UUID>@<NEW_IP>:443?security=reality&sni=www.microsoft.com&fp=chrome&pbk=<PBK>&sid=<SID>&type=tcp&flow=xtls-rprx-vision&encryption=none#VPS-Reality',
  'QR-Hysteria2.png': 'hysteria2://<HY2_PASS>@<NEW_IP>:443/?sni=bing.com&insecure=1#VPS-Hy2',
}
for name, url in URLs.items():
    qrcode.make(url).save(name); print(name)
"

# 8. iPhone 扫码导入 → Mac 自动同步
```

---

## 8. 待办（长期优化）

### 已完成
- [x] **Shadowrocket 永久规则**：`DST-PORT,22,DIRECT`（2026-05-09 验证）
- [x] **写 `setup-vps.sh` 一键脚本**：第 7 节所有步骤已合并（2026-05-08）
- [x] **推到私有 GitHub 仓库**：https://github.com/Furinaaa-Cancan/vps-setup（2026-05-08）
- [x] **修死路由隐患**：setup-vps.sh 加 `trap EXIT` 自动清理临时路由（2026-05-10）

### 持续维护
- [ ] **每月备份** `/etc/sing-box/config.json` 到本地 `~/vps-backup/`（详见 README §备份与密钥轮换）
- [ ] **每年轮换**所有密钥（直接重跑 `./setup-vps.sh <同一个IP>` 即可）
- [ ] **观察 1-2 周**，如果速度长期不满意 → 换香港 CMI / BandwagonHost CN2 GIA

---

*本文档基于 2026-05-08 实战流程整理。下次重装跑通后回来更新踩坑章节。*
