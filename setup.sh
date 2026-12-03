#!/bin/bash
# Oracle Always Free AMD Micro — 加固 + 节点一键脚本
# 配套博客文章：https://1899981.xyz/oracle-micro.html
# 适用：Oracle Always Free AMD Micro，Ubuntu 24.04，区域美西凤凰城
# 运行前：先确认 SSH 密钥登录能用（脚本会收紧 SSH，跑完密码登录就没了）
#        并确认 VCN 安全组已放行 22、443/tcp、443/udp
#
# 用法：
#   1. 打开本文件，把开头的 UUID / HYSTERIA_PASSWORD / XRAY_PRIVATE_KEY / XRAY_SHORT_ID 改成你自己的
#      - UUID：用 `cat /proc/sys/kernel/random/uuid` 生成一个
#      - XRAY_PRIVATE_KEY / XRAY_PUBLIC_KEY / XRAY_SHORT_ID：先跑 `xray x25519` 生成一对密钥（没有 xray 可临时下载一个），私钥和公钥分别填这里，shortId 自己编一个 8 位十六进制
#   2. sudo bash setup.sh
#   3. 脚本跑完会输出 VLESS 链接和 Hysteria2 配置，导入客户端即可
#
# 注意：Oracle 的镜像不要用 ssh.socket 的 drop-in 配置（会把 SSH 搞断），脚本只改 sshd_config。

set -euo pipefail

# ============ 填你自己的值 ============
UUID="YOUR_UUID_HERE"                    # VLESS 客户端 UUID，uuidgen 生成
HYSTERIA_PASSWORD="YOUR_HYSTERIA_PASSWORD_HERE"  # Hysteria2 密码，自己编一个强密码
XRAY_PRIVATE_KEY="YOUR_PRIVATE_KEY_HERE" # xray x25519 生成的私钥
XRAY_PUBLIC_KEY="YOUR_PUBLIC_KEY_HERE"   # xray x25519 生成的公钥（和私钥成对，客户端链接要用）
XRAY_SHORT_ID="YOUR_SHORT_ID_HERE"       # 8 位十六进制，如 a1b2c3d4
# ========================================

if [ "$(id -u)" -ne 0 ]; then
    echo "请用 root 或 sudo 运行：sudo bash setup.sh"
    exit 1
fi

for v in UUID HYSTERIA_PASSWORD XRAY_PRIVATE_KEY XRAY_PUBLIC_KEY XRAY_SHORT_ID; do
    val="${!v}"
    case "$val" in
        YOUR_*_HERE) echo "错误：请先把 $v 改成你自己的值（文件开头的配置区）"; exit 1 ;;
    esac
done

echo "== 1. 系统更新 =="
apt-get update -qq
DEBIAN_FRONTEND=noninteractive apt-get upgrade -y -qq
apt-get install -y -qq curl wget unzip ufw fail2ban socat

echo "== 2. 删 Oracle 镜像自带的 iptables INPUT REJECT =="
# Oracle 的 Ubuntu 镜像自带一条 INPUT REJECT（在 ufw 规则前面），除了 22 外所有端口都不通。
# 必须实时规则和 /etc/iptables/rules.v4 文件里都删掉，否则节点端口不通。
if [ -f /etc/iptables/rules.v4 ]; then
    sed -i '/-A INPUT -j REJECT/d; /--reject-with icmp-host-prohibited/d' /etc/iptables/rules.v4
    echo "已从 /etc/iptables/rules.v4 删除 REJECT 规则"
fi
# 删实时规则（按行号删，避免匹配错）
while true; do
    line=$(iptables -L INPUT --line-numbers -n 2>/dev/null | awk '$2=="REJECT" {print $1; exit}')
    [ -z "$line" ] && break
    iptables -D INPUT "$line"
    echo "已删除实时 INPUT REJECT 规则（行 $line）"
done

echo "== 3. ufw 防火墙 =="
ufw --force reset >/dev/null 2>&1 || true
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp
ufw allow 443/tcp
ufw allow 443/udp
ufw --force enable
ufw status verbose | head -20

echo "== 4. fail2ban（sshd） =="
systemctl enable --now fail2ban

echo "== 5. SSH 收紧（只允许密钥登录） =="
# 只改 sshd_config，不动 ssh.socket（Oracle 镜像用 socket drop-in 会断 SSH）
mkdir -p /etc/ssh/sshd_config.d
cat > /etc/ssh/sshd_config.d/99-hardening.conf <<'EOF'
PasswordAuthentication no
PubkeyAuthentication yes
MaxAuthTries 6
PermitRootLogin prohibit-password
EOF
sshd -t && systemctl reload sshd
echo "SSH 已收紧为密钥登录（请确认你现在就是用密钥登录的，否则会被锁在外面）"

echo "== 6. 开 BBR =="
modprobe tcp_bbr || true
cat > /etc/sysctl.d/99-bbr-tune.conf <<'EOF'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
EOF
echo "tcp_bbr" > /etc/modules-load.d/bbr.conf
sysctl --system >/dev/null 2>&1 || sysctl -p /etc/sysctl.d/99-bbr-tune.conf
sysctl net.ipv4.tcp_congestion_control

echo "== 7. 装 Xray（VLESS + REALITY，443/tcp） =="
XRAY_VERSION="$(curl -s https://api.github.com/repos/XTLS/Xray-core/releases/latest | grep '"tag_name"' | cut -d'"' -f4)"
[ -n "$XRAY_VERSION" ] || { echo "无法获取 Xray 最新版本"; exit 1; }
echo "Xray 版本：$XRAY_VERSION"
ARCH="$(uname -m)"
case "$ARCH" in
    x86_64|amd64) XRAY_ZIP="Xray-linux-64.zip" ;;
    aarch64|arm64) XRAY_ZIP="Xray-linux-arm64-v8a.zip" ;;
    *) echo "不支持的架构：$ARCH"; exit 1 ;;
esac
cd /tmp
wget -q "https://github.com/XTLS/Xray-core/releases/download/${XRAY_VERSION}/${XRAY_ZIP}" -O xray.zip
unzip -o -q xray.zip -d /tmp/xray-dist
install -m 755 /tmp/xray-dist/xray /usr/local/bin/xray
mkdir -p /usr/local/etc/xray
cp /tmp/xray-dist/geoip.dat /tmp/xray-dist/geosite.dat /usr/local/share/ 2>/dev/null || mkdir -p /usr/local/share && cp /tmp/xray-dist/geoip.dat /tmp/xray-dist/geosite.dat /usr/local/share/
cp "$(dirname "$0")/xray-config.json" /usr/local/etc/xray/config.json 2>/dev/null || cp ./xray-config.json /usr/local/etc/xray/config.json
sed -i "s/YOUR_UUID_HERE/${UUID}/g; s/YOUR_PRIVATE_KEY_HERE/${XRAY_PRIVATE_KEY}/g; s/YOUR_SHORT_ID_HERE/${XRAY_SHORT_ID}/g" /usr/local/etc/xray/config.json
cat > /etc/systemd/system/xray.service <<'EOF'
[Unit]
Description=Xray Service
After=network.target nss-lookup.target
[Service]
User=nobody
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE
NoNewPrivileges=true
ExecStart=/usr/local/bin/xray run -config /usr/local/etc/xray/config.json
Restart=on-failure
RestartPreventExitStatus=23
LimitNPROC=10000
LimitNOFILE=1000000
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now xray
sleep 2
systemctl is-active --quiet xray && echo "xray 运行中" || { echo "xray 启动失败"; journalctl -u xray -n 30 --no-pager; exit 1; }

echo "== 8. 装 Hysteria2（443/udp，自签证书） =="
HY_VERSION="$(curl -s https://api.github.com/repos/apernet/hysteria/releases/latest | grep '"tag_name"' | cut -d'"' -f4)"
[ -n "$HY_VERSION" ] || { echo "无法获取 Hysteria2 最新版本"; exit 1; }
echo "Hysteria2 版本：$HY_VERSION"
case "$ARCH" in
    x86_64|amd64) HY_BIN="hysteria-linux-amd64" ;;
    aarch64|arm64) HY_BIN="hysteria-linux-arm64" ;;
esac
wget -q "https://github.com/apernet/hysteria/releases/download/${HY_VERSION}/${HY_BIN}" -O /usr/local/bin/hysteria
chmod 755 /usr/local/bin/hysteria
mkdir -p /etc/hysteria
openssl req -x509 -nodes -newkey ec:<(openssl ecparam -name prime256v1) -keyout /etc/hysteria/key.pem -out /etc/hysteria/cert.pem -subj "/CN=www.bing.com" -days 3650 2>/dev/null
cat > /etc/hysteria/config.yaml <<EOF
listen: :443
tls:
  cert: /etc/hysteria/cert.pem
  key: /etc/hysteria/key.pem
auth:
  type: password
  password: ${HYSTERIA_PASSWORD}
masquerade:
  type: proxy
  proxy:
    url: https://www.bing.com
    rewriteHost: true
EOF
cat > /etc/systemd/system/hysteria-server.service <<'EOF'
[Unit]
Description=Hysteria2 Server
After=network.target
[Service]
ExecStart=/usr/local/bin/hysteria server -c /etc/hysteria/config.yaml
Restart=on-failure
LimitNPROC=10000
LimitNOFILE=1000000
[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
systemctl enable --now hysteria-server
sleep 2
systemctl is-active --quiet hysteria-server && echo "hysteria2 运行中" || { echo "hysteria2 启动失败"; journalctl -u hysteria-server -n 30 --no-pager; exit 1; }

echo "== 完成 =="
IP=$(curl -s -4 --max-time 10 ifconfig.me || hostname -I | awk '{print $1}')
echo ""
echo "VLESS 链接（REALITY，SNI dl.google.com）："
echo "vless://${UUID}@${IP}:443?encryption=none&flow=xtls-rprx-vision&security=reality&sni=dl.google.com&fp=chrome&pbk=${XRAY_PUBLIC_KEY}&sid=${XRAY_SHORT_ID}&type=tcp#oracle-micro-vless"
echo ""
echo "Hysteria2：服务器 ${IP}:443，密码是你填的 HYSTERIA_PASSWORD，SNI www.bing.com，客户端需开启 insecure（自签证书）"
echo ""
echo "验证：换个网络用客户端连上后，访问 https://ifconfig.me 应显示 ${IP}"
echo "保号提醒：免费机长期闲置会被收回，记得每 2 小时跑一轮 CPU + 下载（见博客文章）"
