#!/usr/bin/env bash
set -Eeuo pipefail
. /root/adm/lib/met.sh
ro
[ "$(cfg BBR)" = 1 ] && cat > /etc/sysctl.d/99-adm.conf <<'S'
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.core.somaxconn=65535
net.ipv4.tcp_max_syn_backlog=8192
net.ipv4.tcp_fin_timeout=15
net.ipv4.tcp_tw_reuse=1
net.ipv4.tcp_mtu_probing=1
net.ipv4.ip_local_port_range=10240 65000
net.ipv4.tcp_fastopen=3
net.ipv6.conf.all.disable_ipv6=0
fs.file-max=2097152
S
sysctl -q --system >>"$LOG" 2>&1 || true

cat > /etc/security/limits.d/99-adm.conf <<'S'
* soft nofile 65535
* hard nofile 65535
root soft nofile 65535
root hard nofile 65535
S

# sshd: sin DNS inverso, keepalive, MaxStartups alto
cat > /etc/ssh/sshd_config.d/99-adm.conf <<'S'
UseDNS no
ClientAliveInterval 30
ClientAliveCountMax 6
MaxStartups 200:30:400
MaxSessions 40
LoginGraceTime 20
PermitRootLogin yes
PasswordAuthentication yes
X11Forwarding no
S
systemctl reload ssh 2>/dev/null || systemctl reload sshd 2>/dev/null || true

# journald acotado
sed -i 's/^#\?SystemMaxUse=.*/SystemMaxUse=200M/' /etc/systemd/journald.conf
systemctl restart systemd-journald 2>/dev/null || true

# fail2ban para los tres frentes
cat > /etc/fail2ban/jail.d/adm.conf <<'S'
[DEFAULT]
bantime = 3600
findtime = 600
maxretry = 6
[sshd]
enabled = true
[dropbear]
enabled = true
port = 80,443,8080
[squid]
enabled = true
port = 3128,8080
S
systemctl enable --now fail2ban >>"$LOG" 2>&1 || true
estado_set hardening ok
echo "listo"
