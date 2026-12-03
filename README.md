# Oracle Always Free Micro — 加固 + 节点一键脚本

> 配套博客文章：[Oracle 免费 Micro 实测：两台小鸡的保号与调优](https://1899981.xyz/oracle-micro.html)
> （Bailey 的 AI 折腾笔记，https://1899981.xyz）
>
> 这个仓库是博客文章的配套脚本，不是文章的替代品。完整踩坑记录、原理和截图都在文章里，请先读文章再跑脚本。

## 这个脚本做什么

在一台 Oracle Always Free AMD Micro（1 核 / 1GB / 50GB，Ubuntu 24.04）上做三件事：

1. **基础加固**：系统更新、ufw 默认拒绝、fail2ban、SSH 收紧（只允许密钥登录）。
2. **排掉 Oracle 镜像的坑**：删除 Ubuntu 镜像自带的 iptables `INPUT REJECT` 规则（实时规则和 `/etc/iptables/rules.v4` 文件里都要删），否则除了 22 端口外所有端口都不通。
3. **搭节点**：Xray VLESS + REALITY（443/tcp）与 Hysteria2（443/udp），并开启 BBR。

实测结果（以博客文章为准）：节点跑了好几天没掉线，ChatGPT、Gemini、TikTok 都能打开。Micro 性能只够做代理节点，别指望它跑别的重活。

## 不做什么

- 不帮你抢 A1（ARM）实例——A1 很难抢到，本文作者也没抢到（试了 3163 次，0 次成功）。
- 不改 SSH 的 socket 配置：Oracle 的镜像不要用 `ssh.socket` 的 drop-in 配置，之前这样操作直接把 SSH 搞断过，只能挂启动盘修。脚本只改 `sshd_config`。

## 前置条件

- 一台已开通的 Oracle Always Free AMD Micro，区域美西凤凰城（文章用的就是这个区），Ubuntu 24.04。
- VCN 安全组已放行 22、443/tcp、443/udp。
- 你有 root（或 sudo）权限和 SSH 密钥，**先确认密钥登录能用**，再跑脚本——脚本会收紧 SSH，跑完密码登录就没了。

## 快速开始

```bash
git clone https://github.com/TasoncY/oracle-micro-setup.git
cd oracle-micro-setup
# 先生成 UUID 和 Xray 密钥对（没有 xray 可临时下载一个再跑 xray x25519）
cat /proc/sys/kernel/random/uuid
# 先打开 setup.sh，把开头的 UUID / HYSTERIA_PASSWORD / XRAY_PRIVATE_KEY / XRAY_PUBLIC_KEY / XRAY_SHORT_ID 改成你自己的
sudo bash setup.sh
```

脚本跑完会输出 VLESS 链接和 Hysteria2 配置，导入客户端即可使用。

## 文件说明

| 文件 | 用途 |
|---|---|
| `setup.sh` | 主脚本：加固 + 清 iptables + 装 Xray/Hysteria2 + 开 BBR |
| `xray-config.json` | Xray VLESS + REALITY 配置模板（填你自己的 UUID 和密钥） |
| `README.md` | 本文件 |

## 免责声明

- 个人折腾笔记，仅供学习参考。按脚本操作前请先备份重要数据，操作风险自担。
- 请遵守 Oracle 免费套餐的服务条款，不要用免费实例做违反条款的事。
- 免费套餐的政策、限额可能变化，以 Oracle 官网为准。

## 相关链接

- 博客文章：https://1899981.xyz/oracle-micro.html
- 博客主页：https://1899981.xyz
- 作者 GitHub：https://github.com/TasoncY
