#!/usr/bin/env bash
# VPS 初始化脚本 - 自用科学上网（Ubuntu 24.04 LTS）
# 用法: ssh root@<IP>，然后 bash init.sh
# 上层入口: setup-vps.sh 会自动 scp + 远程执行此脚本

set -euo pipefail

############################################
# 可调参数
############################################
SSH_PORT="${SSH_PORT:-22}"          # 想改 SSH 端口就改这里，例如 22022
TIMEZONE="${TIMEZONE:-Asia/Shanghai}"
SWAP_SIZE_MB="${SWAP_SIZE_MB:-0}"   # VirtFusion 已分配 swap 就保持 0
INSTALL_3XUI="${INSTALL_3XUI:-0}"   # 默认 0（用 sing-box CLI 方案，不要面板）

############################################
# 0. 基础检查
############################################
[[ $EUID -eq 0 ]] || { echo "必须 root 运行"; exit 1; }
. /etc/os-release
[[ "$ID" == "ubuntu" ]] || { echo "本脚本仅支持 Ubuntu"; exit 1; }
[[ "$VERSION_ID" == "24.04" ]] || {
  echo "⚠️  当前系统 $PRETTY_NAME；脚本仅在 Ubuntu 24.04 上测试通过。"
  echo "   如要在其他版本继续，请手动注释掉此检查（注意可能要调整 apt 包名）。"
  exit 1
}

echo "==> 系统: $PRETTY_NAME"
echo "==> 开始初始化..."

############################################
# 1. 时区 + locale
############################################
timedatectl set-timezone "$TIMEZONE"
locale-gen en_US.UTF-8 >/dev/null 2>&1 || true
update-locale LANG=en_US.UTF-8

############################################
# 2. 系统更新 + 常用工具
############################################
export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get upgrade -y
apt-get install -y \
  curl wget vim git htop btop jq unzip \
  net-tools dnsutils mtr-tiny tcpdump \
  ufw fail2ban \
  ca-certificates gnupg lsb-release \
  socat cron rsync

############################################
# 3. 开启 BBR（科学上网核心提速）
############################################
cat >/etc/sysctl.d/99-bbr.conf <<'EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.ipv4.tcp_fastopen=3
net.ipv4.ip_forward=1
net.ipv6.conf.all.forwarding=1
EOF
sysctl --system >/dev/null
echo "==> BBR: $(sysctl -n net.ipv4.tcp_congestion_control)"

############################################
# 4. SSH 加固
############################################
SSHD=/etc/ssh/sshd_config
cp -n "$SSHD" "${SSHD}.bak"
sed -i \
  -e "s/^#\?Port .*/Port ${SSH_PORT}/" \
  -e 's/^#\?PasswordAuthentication .*/PasswordAuthentication no/' \
  -e 's/^#\?PermitRootLogin .*/PermitRootLogin prohibit-password/' \
  -e 's/^#\?PubkeyAuthentication .*/PubkeyAuthentication yes/' \
  "$SSHD"
systemctl restart ssh || systemctl restart sshd

############################################
# 5. 防火墙（UFW）
############################################
ufw --force reset >/dev/null
ufw default deny incoming
ufw default allow outgoing
ufw allow "${SSH_PORT}/tcp" comment 'SSH'
ufw allow 80/tcp   comment 'HTTP'
ufw allow 443/tcp  comment 'HTTPS/Reality'
ufw allow 443/udp  comment 'QUIC/Hysteria'
ufw --force enable

############################################
# 6. fail2ban
############################################
cat >/etc/fail2ban/jail.local <<EOF
[DEFAULT]
bantime  = 1h
findtime = 10m
maxretry = 5

[sshd]
enabled = true
port    = ${SSH_PORT}
EOF
systemctl enable --now fail2ban

############################################
# 7. 自动安全更新
############################################
apt-get install -y unattended-upgrades
dpkg-reconfigure -f noninteractive unattended-upgrades

############################################
# 8. swap（可选，VirtFusion 已给就跳过）
############################################
if [[ "$SWAP_SIZE_MB" -gt 0 ]] && ! swapon --show | grep -q .; then
  fallocate -l "${SWAP_SIZE_MB}M" /swapfile
  chmod 600 /swapfile
  mkswap /swapfile && swapon /swapfile
  echo '/swapfile none swap sw 0 0' >>/etc/fstab
fi

############################################
# 9. 3x-ui 面板（科学上网核心）
############################################
if [[ "$INSTALL_3XUI" == "1" ]]; then
  echo "==> 安装 3x-ui ..."
  bash <(curl -Ls https://raw.githubusercontent.com/mhsanaei/3x-ui/master/install.sh)
fi

############################################
# 完成
############################################
echo ""
echo "================ 初始化完成 ================"
echo "SSH 端口        : ${SSH_PORT}"
echo "时区            : $(timedatectl show -p Timezone --value)"
echo "BBR             : $(sysctl -n net.ipv4.tcp_congestion_control)"
echo "防火墙          : $(ufw status | head -1)"
if [[ "$INSTALL_3XUI" == "1" ]]; then
  echo "下一步          : 浏览器访问 3x-ui 面板（看上面安装时给的端口和路径）"
  echo "                 在面板里建 VLESS+Reality 入站，dest 用 www.microsoft.com:443"
else
  echo "下一步          : 在 setup-vps.sh 中继续部署 sing-box（已禁用 3x-ui）"
fi
echo "============================================="
