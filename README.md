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

## 完整说明

详见 [`SOP-下次重装直接照做.md`](./SOP-下次重装直接照做.md)：
- §0 方案总览（选型理由）
- §2 重装流程（手动版本）
- §4 踩过的坑（避坑速查）
- §5 运维命令
- §7 一键脚本 = 这些命令的合并
