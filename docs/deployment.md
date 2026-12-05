# 用美国 Ubuntu 24.04 服务器部署并验收双协议代理节点

给服务器所有者和部署者使用。目标是在一台专用 Ubuntu 服务器上运行 sing-box，由外部客户端分别通过 TCP 和 UDP 连接，访问目标站点，并确认站点看到预期的服务器出口。美国机房与其他地区使用同一套脚本。具体网站采用的 IP 地理库、地区权限和账户策略需另行验证。

## 1. 网络路径与交付范围

| 路径 | 发起方 → 接收方 | 必须满足 |
| --- | --- | --- |
| 部署管理 | Mac → Ubuntu 的 SSH，默认 TCP 22 | Mac 可达，root 公钥登录成功，scp 可用；云防火墙可仅允许管理员来源。 |
| Reality | 外部客户端 → 公网入口 TCP 443 → sing-box | 云防火墙、主机防火墙及任何 NAT 映射均放行 TCP 443。VPS 能连接模板指定的 Reality 握手目标 www.microsoft.com:443。 |
| Hysteria2 | 外部客户端 → 公网入口 UDP 443 → sing-box | 同一路径放行 UDP 443。服务使用 QUIC 和自签证书。 |
| 业务出站 | sing-box → 目标站点 | 主机 DNS 和出站网络正常；模板使用 direct 出站。规则分流时，仅命中代理的请求从服务器出去。 |

**区分三个地址。** 传给脚本的是 SSH 目标；写入二维码的是服务器通过 ifconfig.me 探测的 IPv4，探测命令失败时可能回退到本机接口地址；网站看到的是服务器的出站地址。这三者在带 NAT、多网卡或独立管理网的环境可能不同。以云商分配或映射的**入站地址**核对二维码，以同一查询服务观测到的**出站地址**验收代理。若入站和出站不同，可在两个客户端节点中将服务器地址改成真实入站地址，保留各自端口与协议参数，并在今后重新导入时再核对。改地址不能补上缺失的端口映射。

当前探测命令没有指定 HTTPS，也没有校验响应一定是合法 IPv4。要求可信地址来源的部署，应先将入口改为从可信配置显式读取并校验。

**可以走标准流程的机器**是获得授权的空白专用主机，运行 Ubuntu 24.04、systemd 和 SSH，具有适配本机架构的 APT 包，两种 443 均可供 sing-box 独占。云端一对一 NAT 可以成立。家用 NAT 需要公网地址、正确的双协议端口转发和稳定的内网主机地址。仅 IPv6、公网入站受运营商 CGNAT 阻隔、网站占用 443、以普通用户加 sudo 登录或普通容器缺少完整系统权限时，应先解决对应条件。脚本不申请公网地址，也不会配置路由器或云安全组。

<a id="preflight"></a>

## 2. 执行前检查

**所有者先确认影响和恢复途径。** 初始化会升级系统包、修改 SSH 配置、重启 SSH、重置 UFW、覆盖 fail2ban 的 jail.local、写入内核参数并开启自动安全更新。部署会写入 /etc/sing-box/config.json 并重启服务。对于已有数据或自定义网络的主机，先在云面板建立可恢复的快照，核实控制台或救援入口可用。已有 443 服务、云端端口规则无权调整，或 SSH 后备入口不明确时，先处理这些问题。

**在 Mac 上准备工具。** 需要 Git、ssh、scp、jq、Python 3、qrcode 和 Pillow。使用 Homebrew 时可用 `brew install jq` 安装 jq。以下命令只在首次准备时运行。

```bash
git clone https://github.com/Furinaaa-Cancan/vps-setup.git
cd vps-setup
python3 -m venv .venv
source .venv/bin/activate
python -m pip install 'qrcode[pil]'
jq --version
python -c 'import qrcode; from PIL import Image'
```

**从 Mac 确认 SSH 对象。** 下文的 203.0.113.10 是文档示例。先替换成实际地址，与所有者或云控制台独立核对首次连接显示的 SSH 主机指纹，然后测试脚本所用身份。

```bash
VPS_IP=203.0.113.10
ssh "root@$VPS_IP" 'hostname'
ssh -o BatchMode=yes -o PreferredAuthentications=publickey "root@$VPS_IP" 'id -u'
route -n get "$VPS_IP"
```

期望第二条 SSH 命令输出 0。只有 ubuntu 等普通账户的云镜像不满足当前入口。Mac 脚本会读取 en0 网关，并尝试先删除到该 IP 的现有主机路由，再添加临时路由；退出时删除新路由。若管理地址依赖 Tailscale、其他 VPN、特定接口或已有静态路由，照跑可能切断管理路径。保留原管理通道，先适配这段路由逻辑，再考虑运行。

**只读核对 Ubuntu 环境。** 下列命令从 Mac 运行。端口输出请查看具体行；命令退出成功本身不能说明端口是否空闲。

```bash
ssh "root@$VPS_IP" 'bash -s' <<'CHECK'
. /etc/os-release
printf 'OS=%s %s PID1=%s ARCH=%s\n' "$ID" "$VERSION_ID" "$(ps -p 1 -o comm=)" "$(dpkg --print-architecture)"
ss -H -ltnp 'sport = :443'
ss -H -lunp 'sport = :443'
systemctl is-active ssh
command -v locale-gen update-locale timedatectl openssl
ip -4 route show default
df -h / /var
CHECK
```

要求系统为 ubuntu 24.04、PID 1 为 systemd、SSH 可用。空白机上两条 ss 查询应无监听行。确认 locale 等前置工具存在、磁盘有空间更新软件，主机允许修改 sysctl 和 UFW。若预装 sing-box，先记录版本、配置目录和服务单元；脚本发现现成二进制后会跳过安装，不会自动替换成已测试版本。

**核对边界网络。** 在云面板或路由器确认两个 443 的规则及目标实例；主机 UFW 无法覆盖上游拒绝规则。实例还需能够解析 DNS，访问 Ubuntu APT 源、sing-box 软件源及公钥下载地址。可从服务器做以下只读检查。部署前没有服务监听时，外部 TCP 探测失败不足以判断安全组配置。

```bash
ssh "root@$VPS_IP" 'getent ahostsv4 www.microsoft.com && curl -fsSL --max-time 10 https://sing-box.app/gpg.key -o /dev/null && curl -gfsSL --max-time 10 "https://deb.sagernet.org/dists/*/InRelease" -o /dev/null'
```

## 3. 部署顺序和凭证

在 Mac 的仓库根目录执行，每次打开新终端后重新激活虚拟环境。多台 VPS 宜各用独立工作目录，避免同名文件相互覆盖。

```bash
source .venv/bin/activate
umask 077
./setup-vps.sh "$VPS_IP"
```

| 阶段 | 实际变化 |
| --- | --- |
| Mac 编排 | 检查 Python 依赖和 jq，处理临时路由，把 init.sh 上传到 /root/ 并用 root 执行。 |
| Ubuntu 初始化 | 默认时区 Asia/Shanghai；配置 BBR、SSH、UFW、fail2ban 和自动安全更新。UFW 默认允许 TCP 22、80、443 及 UDP 443。80 是脚本现有规则，两个节点均不依赖公网 TCP 80。 |
| sing-box 配置 | 必要时通过 APT 安装，生成 UUID、Reality 密钥对、short ID、Hy2 密码。首次生成自签证书；检测到现有证书时会复用。脚本写配置后运行 sing-box check，再启用和重启 systemd 服务。 |
| Mac 交付 | 拉回配置、生成两张二维码和凭证文件。此时仍要做外部网络验收。 |

| 产物（Mac 仓库根目录） | 内容与保管 |
| --- | --- |
| `QR-VLESS-Reality.png`、`QR-Hysteria2-Brutal.png` | 各自包含完整节点凭证，仅交给获授权的客户端。 |
| `凭证-当前.txt` | 两个链接和连接参数，适合转存密码管理器。 |
| `singbox-config.json` | 含 Reality 私钥和 Hy2 密码的服务端配置。完整恢复还需要 /etc/sing-box/cert/。 |

本地 umask 只约束新建文件。检查旧副本、备份和远程配置的访问权限；Git 忽略规则只防止通常的误提交。Hy2 默认链接包含 `insecure=1`，客户端会跳过正常的证书身份校验。若验收要求能验证服务端身份，当前默认 Hy2 链接不满足该要求，需要受信证书或客户端支持的证书固定，再重新验收。链接中的上下行带宽参数属于客户端扩展，导入后查看实际设置，不能据此承诺速率。[Hysteria 2 URI 规范](https://v2.hysteria.network/docs/developers/URI-Scheme/)

<a id="acceptance"></a>

## 4. 针对目标主机的验收

**A · 系统与服务。** 保留已有管理连接，从第二个终端重新用密钥登录。以下命令在 VPS 上以 root 身份运行。

```bash
sing-box version
sing-box check -c /etc/sing-box/config.json
systemctl is-enabled sing-box
systemctl is-active sing-box
ss -H -ltnp 'sport = :443'
ss -H -lunp 'sport = :443'
ufw status verbose
sshd -t
sshd -T | grep -E '^(port|passwordauthentication|permitrootlogin|pubkeyauthentication) '
```

通过标准为配置有效、服务 enabled 且 active，TCP 和 UDP 两行的端口及进程均属于 sing-box，UFW 规则符合预期。检查公钥登录有效、密码登录禁用；若有 Match 段，用实际来源替换示例值后运行 `sshd -T -C user=root,addr=203.0.113.20,host=admin.example` 检查条件生效值。Ubuntu 的 sshd_config.d 片段可能先于主文件生效，脚本对主文件的编辑不足以单独证明加固成功。[Ubuntu OpenSSH 配置说明](https://ubuntu.com/server/docs/how-to/security/openssh-server/)

**B · 实际连接与出口。** 在 VPS 上执行 `curl -4fsS --max-time 10 https://api4.ipify.org`，记下出站 IPv4。也可以使用自己控制的 HTTPS 回显服务。以下测试使用同一个 IPv4 查询站点。

1. 在另一张网络上操作客户端，例如 iPhone 使用蜂窝网络。先直连查询一次，记下客户端基线。通过 iPhone 的 Shadowrocket 扫码，核对两个节点的地址都是已确认可入站的公网地址。
2. 单独选定 `VPS-Reality`，让测试站点明确走该节点，关闭自动选择或故障回退。用新连接访问查询站点和一个业务 HTTPS 目标。在客户端连接记录中核对选中的节点，记录查询结果。
3. 断开第一条线路，单独选定 `VPS-Hy2-Brutal`，重新建立连接并重复同一组请求。Hy2 实际认证并传回数据才能证明公网 UDP 路径可用。必要时在 VPS 同时观察 `journalctl -u sing-box -f`。
4. 两次查询都应返回预期的服务器出站 IPv4，两个业务请求都应成功。若客户端直连和服务器本来就是同一公网出口，改用独立网络再测。若服务商使用多出口，分别确认实际请求在选定节点出现，并与服务商确认预期出口范围。

| 验收记录 | 填写内容 |
| --- | --- |
| 环境 | UTC 时间、Ubuntu 与 sing-box 版本、客户端版本、测试网络 |
| 管理与监听 | 第二次密钥登录结果、服务状态、TCP/UDP 443 的所属进程 |
| Reality / Hy2 各一行 | 所选节点、实际命中规则、HTTPS 请求结果、观测出口与预期出口是否一致 |
| 结论 | 两条均通过 / 仅 TCP 通过 / 仅 UDP 通过 / 均未通过，附失败阶段 |

记录中省略私钥、密码、完整节点 URI 和二维码。若只通过一条线路，按单协议可用交付，不将整机标记为双协议通过。

## 5. 中断、恢复与定位

| 现象 | 检查及恢复动作 |
| --- | --- |
| 初始化后 SSH 中断 | 保留现有会话，使用云控制台检查 sshd 有效配置、密钥、UFW 和云规则。恢复第二次密钥登录后再继续。 |
| 配置校验失败或服务反复重启 | 查看 journalctl -u sing-box -n 80、systemctl cat sing-box、证书路径和端口占用。服务单元可能加载整个配置目录；同时检查旧目录内残留的其他 JSON。 |
| 两条节点均显示失败 | 核对二维码中的入站 IP、NAT 映射和云规则；确认导入的是此次生成的凭证。只有 Hy2 失败时，优先核对 UDP 路径、密码和客户端证书设置。 |
| 访问成功但出口未改变 | 查看该请求命中的规则和节点，检查自动回退、缓存与其他 VPN，再从独立网络建新连接。 |
| 需要撤销部署 | 整机快照可恢复系统包、SSH、UFW 和 sing-box 的原始状态。只有代理配置变更时，可从私有备份恢复原配置和对应证书，校验后重启。核对云侧规则和外部连通性。 |

直接重跑会重新生成节点密码及 Reality 密钥、覆盖配置，并再做一次系统初始化。先定位中断阶段；本地配置副本或删除仓库都不能撤销系统改动。[备份与运维命令](operations.md) · [按症状排查](troubleshooting.md)

<a id="evidence"></a>

## 6. 已验证的范围与依据

| 检查 | 条件与结果 |
| --- | --- |
| 配置与协议 | 2026-12-04，macOS arm64，官方 sing-box 1.14.7 发布包，下载后核对发布资产 SHA-256。从仓库部署脚本提取两入站模板，用一次性凭证和按脚本命令生成的 ECDSA 证书执行 sing-box check，通过。 |
| 双协议数据传输 | 用同一服务端模板在回环接口、高位端口启动 sing-box，把 Reality 握手目标替换为本地 TLS 1.3 服务。两个独立 sing-box 客户端分别使用 Reality/Vision 和 Hy2，经各自 SOCKS 入口请求测试 HTTP 服务，均返回预期正文。 |
| Ubuntu 软件来源 | 已核对脚本采用的 APT 公钥地址、仓库 InRelease 以及 amd64、arm64 包索引可读取。部署脚本未锁定 sing-box 版本，安装时应记录实际版本。 |
| 目标环境 | 本次未在指定美国 Ubuntu 实例上执行系统初始化，也未实测其公网、Shadowrocket 或网站地区识别。完成第 4 节后，才有该实例的验收结论。 |

实现以 [Mac 编排](../setup-vps.sh) 和 [Ubuntu 初始化](../init.sh) 为准。上游资料包括 [1.14.7 发布记录](https://github.com/SagerNet/sing-box/releases/tag/v1.14.7)、[APT 安装](https://sing-box.sagernet.org/installation/package-manager/)、[VLESS 入站](https://sing-box.sagernet.org/configuration/inbound/vless/)、[Reality TLS](https://sing-box.sagernet.org/configuration/shared/tls/) 和 [Hysteria2 入站](https://sing-box.sagernet.org/configuration/inbound/hysteria2/)。

[返回仓库首页](../README.md)
