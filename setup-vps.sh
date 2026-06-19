#!/usr/bin/env bash
# 一键部署：从空 Ubuntu 24.04 VPS → VLESS+Reality+Vision + Hysteria2 + 二维码
# 用法：./setup-vps.sh <VPS_IP>
#
# 前提：
#   - VPS 已开机，root SSH 密钥登录可用（key 已上传到面板）
#   - 本地 ~/.ssh/id_ed25519 私钥存在
#   - 本机已装 python3 + qrcode 库（pip3 install qrcode[pil]）

set -euo pipefail

# ============ 参数 ============
IP="${1:?用法: $0 <VPS_IP>}"
DIR="$(cd "$(dirname "$0")" && pwd)"
TS="$(date +%Y%m%d-%H%M%S)"

echo "================================================"
echo "  VPS 一键部署 → $IP"
echo "  本地工作目录: $DIR"
echo "================================================"

# ============ 0. 预检 ============
command -v jq >/dev/null || { echo "❌ 缺 jq: brew install jq"; exit 1; }
python3 -c "import qrcode" 2>/dev/null || { echo "❌ 缺 qrcode: pip3 install qrcode[pil]"; exit 1; }
[[ -f "$DIR/init.sh" ]] || { echo "❌ 找不到 $DIR/init.sh"; exit 1; }

# ============ 1. 临时路由（绕开 Shadowrocket）============
# 仅本次部署期间生效，脚本退出（成功/失败/中断）时自动清理。
# 永久解靠 Shadowrocket 规则：[Rule] 段顶部 `DST-PORT,22,DIRECT`。
echo ""
echo "==> [1/6] 加临时路由（如有 sudo 提示请输密码）"
ROUTE_ADDED=0
GW=$(ipconfig getoption en0 router 2>/dev/null || true)
if [[ -z "$GW" ]]; then
  echo "⚠️  en0 网关未取到，跳过路由（可能不在 Wi-Fi/有线网络）"
else
  sudo route -n delete -host "$IP" 2>/dev/null || true
  sudo route -n add -host "$IP" "$GW"
  ROUTE_ADDED=1
  echo "    路由: $IP → $GW (en0)（脚本退出时会自动清理）"
fi

cleanup_route() {
  if [[ "$ROUTE_ADDED" == "1" ]]; then
    sudo route -n delete -host "$IP" 2>/dev/null || true
    echo "    🧹 临时路由已清理（避免换 WiFi 后变死路由 → 全网瘫痪）"
  fi
}
trap cleanup_route EXIT

# ============ 2. 系统初始化 ============
echo ""
echo "==> [2/6] 上传并执行 init.sh（系统加固 / BBR / UFW / fail2ban）"
scp -q -o StrictHostKeyChecking=accept-new "$DIR/init.sh" "root@$IP:/root/init.sh"
ssh -o StrictHostKeyChecking=accept-new "root@$IP" 'INSTALL_3XUI=0 bash /root/init.sh' 2>&1 \
  | grep -E '==>|完成|BBR|时区|防火墙' || true

# ============ 3. 远程安装 sing-box + 生成密钥 + 写配置 + 启动 ============
echo ""
echo "==> [3/6] 部署 sing-box（VLESS+Reality+Vision / Hysteria2）"
RESULT=$(ssh "root@$IP" 'bash -s' <<'REMOTE'
set -e
# 装 sing-box
if ! command -v sing-box >/dev/null 2>&1; then
  install -d -m 0755 /etc/apt/keyrings
  curl -fsSL https://sing-box.app/gpg.key -o /etc/apt/keyrings/sagernet.asc
  chmod a+r /etc/apt/keyrings/sagernet.asc
  echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/sagernet.asc] https://deb.sagernet.org/ * *" \
    > /etc/apt/sources.list.d/sagernet.list
  apt-get update -qq
  apt-get install -y -qq sing-box >/dev/null
fi

# 生成全套新密钥
RKEYS=$(sing-box generate reality-keypair)
PRIV=$(echo "$RKEYS" | awk '/Private/{print $2}')
PUB=$(echo "$RKEYS"  | awk '/Public/{print $2}')
UUID=$(sing-box generate uuid)
SID=$(openssl rand -hex 4)
HY2=$(openssl rand -base64 24 | tr -d '=+/' | cut -c1-30)
IP_PUB=$(curl -s4 -m 5 ifconfig.me 2>/dev/null || hostname -I | awk '{print $1}')

# 自签证书 for Hysteria2
mkdir -p /etc/sing-box/cert
[[ -f /etc/sing-box/cert/cert.pem ]] || {
  openssl ecparam -genkey -name prime256v1 -out /etc/sing-box/cert/key.pem 2>/dev/null
  openssl req -new -x509 -days 3650 -key /etc/sing-box/cert/key.pem \
    -out /etc/sing-box/cert/cert.pem -subj "/CN=bing.com" 2>/dev/null
  chmod 600 /etc/sing-box/cert/*.pem
}

# 配置文件
cat > /etc/sing-box/config.json <<JSON
{
  "log": {"level": "info", "timestamp": true},
  "inbounds": [
    {
      "type": "vless", "tag": "vless-reality",
      "listen": "::", "listen_port": 443,
      "users": [{"uuid": "${UUID}", "flow": "xtls-rprx-vision"}],
      "tls": {
        "enabled": true,
        "server_name": "www.microsoft.com",
        "reality": {
          "enabled": true,
          "handshake": {"server": "www.microsoft.com", "server_port": 443},
          "private_key": "${PRIV}",
          "short_id": ["${SID}"]
        }
      }
    },
    {
      "type": "hysteria2", "tag": "hy2",
      "listen": "::", "listen_port": 443,
      "users": [{"password": "${HY2}"}],
      "masquerade": "https://bing.com",
      "tls": {
        "enabled": true, "alpn": ["h3"],
        "certificate_path": "/etc/sing-box/cert/cert.pem",
        "key_path": "/etc/sing-box/cert/key.pem"
      }
    }
  ],
  "outbounds": [{"type": "direct", "tag": "direct"}]
}
JSON

sing-box check -c /etc/sing-box/config.json >/dev/null
systemctl enable sing-box >/dev/null 2>&1
systemctl restart sing-box
sleep 2

# 输出结构化结果（夹在 sentinel 之间）
echo "===RESULT_BEGIN==="
printf '{"ip":"%s","uuid":"%s","pbk":"%s","sid":"%s","hy2":"%s"}\n' \
  "$IP_PUB" "$UUID" "$PUB" "$SID" "$HY2"
echo "===RESULT_END==="
REMOTE
)

# ============ 4. 解析结果 ============
JSON=$(echo "$RESULT" | awk '/===RESULT_BEGIN===/{f=1;next}/===RESULT_END===/{f=0}f' | head -1)
[[ -n "$JSON" ]] || { echo "❌ 未捕获到结果，原始输出："; echo "$RESULT"; exit 1; }

IP_PUB=$(echo "$JSON" | jq -r .ip)
UUID=$(  echo "$JSON" | jq -r .uuid)
PBK=$(   echo "$JSON" | jq -r .pbk)
SID=$(   echo "$JSON" | jq -r .sid)
HY2=$(   echo "$JSON" | jq -r .hy2)

VLESS_URL="vless://${UUID}@${IP_PUB}:443?security=reality&sni=www.microsoft.com&fp=chrome&pbk=${PBK}&sid=${SID}&type=tcp&flow=xtls-rprx-vision&encryption=none#VPS-Reality"
# Hy2 默认带 Brutal 带宽参数（无视丢包硬冲，治电信线路）。
# 注意: upmbps/downmbps 是 Hy1 写法，Shadowrocket 对 Hy2 不一定读 →
#       导入后确认节点「下载/上传带宽」= 30/10，空了手填才真生效（发飘就调低下载到 15~20）。
HY2_URL="hysteria2://${HY2}@${IP_PUB}:443/?sni=bing.com&insecure=1&upmbps=10&downmbps=30#VPS-Hy2-Brutal"

# ============ 5. 备份配置 + 生成二维码 + 凭证文件 ============
echo ""
echo "==> [4/6] 拉回 sing-box 配置备份"
scp -q "root@$IP:/etc/sing-box/config.json" "$DIR/singbox-config.json"

echo "==> [5/6] 本地生成二维码 PNG"
python3 - <<PY
import qrcode
for name, url in [("QR-VLESS-Reality.png", "$VLESS_URL"),
                  ("QR-Hysteria2-Brutal.png", "$HY2_URL")]:
    qrcode.make(url).save("$DIR/" + name)
    print("    ✓", name)
PY

echo "==> [6/6] 写凭证文档 → 凭证-当前.txt"
cat > "$DIR/凭证-当前.txt" <<DOC
================================================================
  极络云 VPS - sing-box 部署凭证（一键脚本生成）
  生成时间: $(date "+%Y-%m-%d %H:%M:%S")
  IP: $IP_PUB
  ⚠️ 保存到密码管理器后请删除此文件
================================================================

【订阅链接 - 直接复制或扫码】

▼ VLESS + Reality + Vision  （TCP 443，主线路，抗封锁最强）
$VLESS_URL

▼ Hysteria2 + Brutal  （UDP 443，丢包线路提速；导入后确认节点 下载/上传带宽=30/10，空了手填才生效）
$HY2_URL

================================================================
【明细参数】
SSH 登录    : ssh root@$IP_PUB

VLESS:
  UUID        : $UUID
  Flow        : xtls-rprx-vision
  SNI         : www.microsoft.com
  Fingerprint : chrome
  PublicKey   : $PBK
  ShortId     : $SID

Hysteria2:
  Password    : $HY2
  SNI         : bing.com
  Insecure    : true（自签证书）

================================================================
【运维】
状态:  ssh root@$IP_PUB 'systemctl status sing-box'
日志:  ssh root@$IP_PUB 'journalctl -u sing-box -f'
重启:  ssh root@$IP_PUB 'systemctl restart sing-box'
备份:  scp root@$IP_PUB:/etc/sing-box/config.json ~/vps-backup/singbox-\$(date +%F).json
================================================================
DOC

# ============ 完成 ============
echo ""
echo "================================================"
echo "  ✅ 部署完成（耗时 ~3-5 分钟）"
echo "================================================"
echo ""
echo "📱 二维码已生成（即将打开）："
echo "   $DIR/QR-VLESS-Reality.png"
echo "   $DIR/QR-Hysteria2-Brutal.png"
echo ""
echo "📄 凭证文件: $DIR/凭证-当前.txt"
echo ""
echo "下一步："
echo "   1. iPhone Shadowrocket 扫两个二维码"
echo "   2. 测试访问 google.com（VPS-Reality）+ fast.com 测速"
echo "   3. 确认无误后保存凭证到密码管理器并删除 凭证-当前.txt"
echo ""

open "$DIR/QR-VLESS-Reality.png" "$DIR/QR-Hysteria2-Brutal.png" 2>/dev/null || true
