#!/bin/bash
# Лабораторна 6: модель OSI, інкапсуляція (HTTP, FTP). Запуск: sudo bash lab6.sh
# PC1 - VM (DHCP-сервер, NAT, веб-сервер nginx, FTP-сервер vsftpd), PC2 - клієнт (мережевий простір імен).
[ "$(id -u)" = 0 ] || { echo "Запусти через sudo"; exit 1; }
H=http://10.0.2.2:8765; U=${SUDO_USER:-root}; W=/run/lab6; E=/home/$U/lab6_out
WAN=enp0s3; LAN=br-lab; NET=10.0.0.0/24
export LANG=C.UTF-8
UIDN=$(id -u "$U")
mkdir -p $W/hooks $W/nohooks $E; chmod 755 $W $W/hooks $W/nohooks
echo "### Встановлення nginx, vsftpd, net-tools"
command -v nginx >/dev/null && command -v vsftpd >/dev/null && command -v route >/dev/null && command -v w3m >/dev/null || DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=600 install -y -qq nginx vsftpd net-tools curl w3m >/dev/null || { echo "apt не спрацював"; exit 1; }

OLDFWD=$(sysctl -n net.ipv4.ip_forward)
iptables-save > $W/iptables_before.rules
[ -f /etc/dhcp/dhcpd.conf.lab6bak ] || cp /etc/dhcp/dhcpd.conf /etc/dhcp/dhcpd.conf.lab6bak
[ -f /etc/vsftpd.conf.lab6bak ] || cp /etc/vsftpd.conf /etc/vsftpd.conf.lab6bak

cleanup(){
  systemctl stop isc-dhcp-server nginx vsftpd 2>/dev/null; systemctl disable isc-dhcp-server nginx vsftpd >/dev/null 2>&1
  pkill -u "$U" -f 'gnome-session-inhibit.*lab6' 2>/dev/null; pkill -x tcpdump 2>/dev/null; pkill -u "$U" -x wireshark 2>/dev/null; pkill -u "$U" firefox 2>/dev/null; pkill -f dhclient-lab6 2>/dev/null
  ip netns del pc2 2>/dev/null; ip link del br-lab 2>/dev/null
  iptables -t nat -F; iptables-restore < $W/iptables_before.rules
  sysctl -qw net.ipv4.ip_forward=$OLDFWD; stty sane 2>/dev/null
}
trap cleanup EXIT
setsid runuser -u "$U" -- env XDG_RUNTIME_DIR=/run/user/$UIDN DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$UIDN/bus gnome-session-inhibit --inhibit idle --reason lab6 sleep 1200 >/dev/null 2>&1 &
ip netns del pc2 2>/dev/null; ip link del br-lab 2>/dev/null; pkill -f dhclient-lab6 2>/dev/null

# --- стенд: PC1 (міст br-lab) і PC2, з'єднані віртуальним кабелем
ip link add br-lab type bridge; ip link set br-lab up; ip addr add 10.0.0.1/24 dev br-lab
ip netns add pc2; ip link add p-pc2 type veth peer name eth0 netns pc2
ip link set p-pc2 master br-lab up; ip -n pc2 link set lo up; ip -n pc2 link set eth0 up
echo 'make_resolv_conf(){ :; }' > $W/hooks/zz
cat > /etc/dhcp/dhclient-lab6.conf <<'C'
send host-name = gethostname();
request subnet-mask, broadcast-address, routers, domain-name, domain-name-servers;
timeout 20;
C
cat > /etc/dhcp/dhcpd.conf <<'C'
authoritative;
default-lease-time 600;
max-lease-time 7200;
option subnet-mask 255.255.255.0;
option broadcast-address 10.0.0.255;
option routers 10.0.0.1;
option domain-name-servers 8.8.8.8;

subnet 10.0.0.0 netmask 255.255.255.0 {
  range 10.0.0.10 10.0.0.20;
}
C
echo 'INTERFACESv4="br-lab"' > /etc/default/isc-dhcp-server; echo 'INTERFACESv6=""' >> /etc/default/isc-dhcp-server
: > /var/lib/dhcp/dhcpd.leases

# --- веб-сервер і FTP-сервер на PC1
cat > /var/www/html/index.html <<'C'
<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>PC1 - lab 6</title></head>
<body><h1>PC1: веб-сервер nginx</h1>
<p>Лабораторна робота 6. Інкапсуляція та декапсуляція на прикладі протоколу HTTP.</p>
<p>Сюкало Діана, ІО-34</p></body></html>
C
cat > /etc/vsftpd.conf <<'C'
listen=YES
listen_ipv6=NO
anonymous_enable=YES
local_enable=NO
write_enable=NO
anon_root=/srv/ftp
no_anon_password=YES
pasv_enable=YES
pasv_min_port=40000
pasv_max_port=40010
secure_chroot_dir=/var/run/vsftpd/empty
pam_service_name=vsftpd
C
mkdir -p /srv/ftp; printf 'Lab 6: FTP session test file\nPC1 -> PC2\n' > /srv/ftp/lab6.txt; chmod 644 /srv/ftp/lab6.txt

say(){ clear; printf '\e[1;33m===== %s =====\e[0m\n\n' "$1"; echo "##### $1" >> $E/log.txt; }
c1(){ printf '\e[1;32m%s@%s (PC1)\e[0m$ sudo %s\n' "$U" "$(hostname)" "${2:-$1}"; echo "PC1# $1" >> $E/log.txt; bash -c "$1" 2>&1 | tee -a $E/log.txt; echo; }
in2(){ ip netns exec pc2 unshare -u -m bash -c 'hostname pc2-client; mount --bind /run/lab6/hooks /etc/dhcp/dhclient-enter-hooks.d; mount --bind /run/lab6/nohooks /etc/dhcp/dhclient-exit-hooks.d; '"$1"; }
c2(){ printf '\e[1;36mroot@pc2-client (PC2)\e[0m# %s\n' "${2:-$1}"; echo "PC2# $1" >> $E/log.txt; in2 "cd $E; $1" 2>&1 | tee -a $E/log.txt; echo; }
shot(){ stty sane 2>/dev/null; sleep 2; curl -s --max-time 40 -X POST $H/shot/$1 >/dev/null; sleep 1; }
cap(){ tcpdump -q -i br-lab -Z root -w $E/$1.pcap ${2:-} >/dev/null 2>&1 & echo $! > $W/tp_$1; sleep 1; }
capend(){ sleep 1; kill $(cat $W/tp_$1) 2>/dev/null; sleep 1; chown $U: $E/*.pcap; }
XA(){ ls /run/user/$UIDN/.mutter-Xwaylandauth* /run/user/$UIDN/gdm/Xauthority 2>/dev/null | head -1; }
wsx(){ # wsx <аргументи wireshark>
  C=/tmp/lab6ws; rm -rf $C; mkdir -p $C
  printf 'gui.geometry_main_maximized: TRUE\n' > $C/recent; printf 'gui.update.enabled: FALSE\n' > $C/preferences; chown -R $U $C
  setsid runuser -u "$U" -- env XDG_RUNTIME_DIR=/run/user/$UIDN DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$UIDN/bus sg wireshark -c "env WIRESHARK_CONFIG_DIR=$C DISPLAY=${DISPLAY:-:0} XAUTHORITY=$(XA) wireshark $*" </dev/null >>/tmp/lab6ws.log 2>&1 &
  sleep 15
}
wsend(){ pkill -u "$U" -x wireshark; sleep 2; stty sane 2>/dev/null; }
DC='dhclient -1 -v -cf /etc/dhcp/dhclient-lab6.conf -lf /var/lib/dhcp/dhclient-lab6.leases -pf /run/dhclient-lab6.pid eth0'
dhstop(){ pkill -f dhclient-lab6; sleep 1; in2 "ip addr flush dev eth0"; }
P=$E/ffprof; rm -rf $P; mkdir -p $P
cat > $P/user.js <<'C'
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.startup.homepage_override.mstone", "ignore");
user_pref("browser.aboutwelcome.enabled", false);
user_pref("datareporting.policy.dataSubmissionPolicyBypassNotification", true);
user_pref("toolkit.telemetry.reportingpolicy.firstRun", false);
user_pref("network.captive-portal-service.enabled", false);
user_pref("network.connectivity-service.enabled", false);
user_pref("network.trr.mode", 5);
user_pref("app.normandy.enabled", false);
user_pref("browser.safebrowsing.update.enabled", false);
user_pref("extensions.update.enabled", false);
user_pref("app.update.auto", false);
C
chown -R $U: $P
: > $E/log_b.txt
ip -n pc2 link set eth0 down; ip -n pc2 link set eth0 address 52:6b:21:ee:16:f0; ip -n pc2 link set eth0 up
systemctl restart isc-dhcp-server nginx
sysctl -qw net.ipv4.ip_forward=1; iptables -t nat -A POSTROUTING -s $NET -o $WAN -j MASQUERADE
rm -f /var/lib/dhcp/dhclient-lab6.leases; in2 "$DC" >/dev/null 2>&1; sleep 1
# сеанс HTTP з браузера PC2: скорочена DHCP-сесія, ARP, TCP, HTTP
dhstop; ip neigh flush dev br-lab; ip -n pc2 neigh flush all
cap http2
in2 "$DC" >/dev/null 2>&1; sleep 1
ip netns exec pc2 bash -c "mount -t cgroup2 cgroup2 /sys/fs/cgroup; exec setsid runuser -u $U -- env XDG_RUNTIME_DIR=/run/user/$UIDN DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$UIDN/bus DISPLAY=${DISPLAY:-:0} XAUTHORITY=$(XA) firefox --new-instance --profile $P http://10.0.0.1/" </dev/null >$W/ffb.log 2>&1 &
sleep 30
curl -s -T $W/ffb.log $H/up/ffb.log >/dev/null
if pgrep -u "$U" -f "firefox.*ffprof" >/dev/null; then
  shot 10_browser; pkill -u "$U" firefox; sleep 4
else
  say "7. Браузер на PC2: відкриття сторінки PC1"
  printf '\e[1;36mroot@pc2-client (PC2)\e[0m# w3m http://10.0.0.1/\n'; sleep 1
  (sleep 6; curl -s --max-time 40 -X POST $H/shot/10_browser >/dev/null) &
  in2 "TERM=xterm-256color timeout --foreground -s KILL 12 w3m -o confirm_qq=0 http://10.0.0.1/"; stty sane; sleep 2
fi
capend http2
N=$(tshark -r $E/http2.pcap -Y http.request -T fields -e frame.number 2>/dev/null | head -1)
wsx -r $E/http2.pcap -Y "'dhcp||arp||tcp.port==80'" -g ${N:-1}
shot 11_ws_http_live; wsend
N=$(tshark -r $E/http2.pcap -Y http.response -T fields -e frame.number 2>/dev/null | head -1)
say "8. HTTP-сеанс з браузера: від DHCP до закриття з'єднання"
c1 "tshark -r $E/http2.pcap -Y 'dhcp||arp||tcp.port==80' 2>/dev/null | cut -c1-150" "tshark -r http2.pcap -Y 'dhcp||arp||tcp.port==80'"
shot 15_http_session
chown -R $U: $E
for f in log_b.txt http2.pcap; do curl -s --max-time 60 -T "$E/$f" $H/up/$f >/dev/null; done
curl -s -T $W/ffb.log $H/up/ffb.log >/dev/null
cp /etc/dhcp/dhcpd.conf.lab6bak /etc/dhcp/dhcpd.conf; cp /etc/vsftpd.conf.lab6bak /etc/vsftpd.conf
clear; echo "ГОТОВО (браузер)."
