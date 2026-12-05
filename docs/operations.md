# 日常运维

以下命令在 VPS 的 SSH 会话中执行。首次部署和客户端导入见[部署指南](deployment.md)。

## 查看服务和端口

```bash
systemctl status sing-box --no-pager
journalctl -u sing-box -n 80 --no-pager
ss -ltnp 'sport = :443'
ss -lunp 'sport = :443'
```

客户端发起请求时，可用 `journalctl -u sing-box -f` 观察新日志。TCP 和 UDP 的 443 监听应同时存在。要核对防火墙、SSH 加固或拥塞控制，可运行以下只读检查。

```bash
ufw status verbose
sshd -T | grep -E '^(port|passwordauthentication|permitrootlogin|pubkeyauthentication) '
fail2ban-client status sshd
sysctl net.ipv4.tcp_congestion_control
```

## 备份与修改配置

主配置位于 `/etc/sing-box/config.json`，Hy2 证书与私钥位于 `/etc/sing-box/cert/`。部署脚本只拉回主配置。若要恢复同一组证书，在 **Mac** 上把整个目录备份到私有位置。

```bash
VPS_IP=203.0.113.10   # 改成自己的地址
umask 077
backup_dir=$(mktemp -d "$HOME/sing-box-backup.XXXXXX")
scp -rp "root@$VPS_IP:/etc/sing-box" "$backup_dir/"
```

修改服务器配置后，在 **VPS** 上先校验语法，通过后再重启并查看状态。

```bash
sing-box check -c /etc/sing-box/config.json &&
  systemctl restart sing-box &&
  systemctl is-active sing-box
```

## 更新与凭证轮换

- **更新软件**。先备份，记录 `sing-box version`，再用 `apt-get update` 和 `apt-cache policy sing-box` 查看候选版本。确认配置兼容后，用 `apt-get install --only-upgrade sing-box` 更新，再做配置、监听和客户端检查。
- **轮换节点凭证**。在专用 VPS 上重跑部署会重置 UFW、覆盖服务端配置、生成新凭证，并替换 Mac 上同名文件。先保存自定义配置，安排客户端重新导入。
- **区分证书与节点密码**。重新部署会轮换 Reality 密钥与 Hy2 密码。现有 Hy2 证书存在时脚本会复用它。若需要更换证书，应单独处理证书和私钥。

## 重装与中断恢复

如果初始化阶段失败，根据最后一条 SSH 或包管理器错误修复原因。若部署已进入写配置和重启阶段，先查看服务状态，确认磁盘上的配置及客户端凭证属于哪一次部署，再决定重跑或恢复备份。恢复整目录备份时应一并恢复配置、证书、私钥及其权限，随后重新做服务端和客户端验收。

自动化入口中的远程部署代码是当前配置的来源。[早期手工重装笔记](https://github.com/Furinaaa-Cancan/vps-setup/blob/a9c1daa89cd873ec735b474f04d814e00042809e/SOP-%E4%B8%8B%E6%AC%A1%E9%87%8D%E8%A3%85%E7%9B%B4%E6%8E%A5%E7%85%A7%E5%81%9A.md)保留了早期部署过程，当时的实例地址、磁盘目录和产物名称仅作历史参考。

[返回仓库首页](../README.md)
