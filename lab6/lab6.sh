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
command -v nginx >/dev/null && command -v vsftpd >/dev/null && command -v route >/dev/null || DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=600 install -y -qq nginx vsftpd net-tools curl >/dev/null || { echo "apt не спрацював"; exit 1; }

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
: > $E/log.txt; rm -f $E/*.pcap /var/lib/dhcp/dhclient-lab6.leases

# ================= 1. Стенд =================
say "1. PC1 і PC2 з'єднані через Ethernet"
printf '\e[1;32m%s@%s (PC1)\e[0m$ whoami; hostname; date\n' "$U" "$(hostname)"; echo "$U"; hostname; date; echo
c1 "ip -br addr show br-lab; bridge link" "ip -br addr show br-lab; bridge link"
c2 "ip -br link show eth0"
shot 01_link

say "2. DHCP-сервер на PC1"
c1 "cat /etc/dhcp/dhcpd.conf"
c1 "systemctl restart isc-dhcp-server; systemctl --no-pager status isc-dhcp-server | head -4" "systemctl start isc-dhcp-server (dhcpd)"
shot 02_dhcpd

say "3. NAT на PC1"
c1 "sysctl -w net.ipv4.ip_forward=1"
c1 "iptables -t nat -A POSTROUTING -s $NET -o $WAN -j MASQUERADE; iptables -t nat -L POSTROUTING -n -v" "iptables -t nat -A POSTROUTING -s $NET -o $WAN -j MASQUERADE"
shot 03_nat

# ================= 2. DHCP і ARP =================
say "4. Wireshark на PC1, PC2 отримує IP-адресу по DHCP"
cap dhcp
wsx -k -i br-lab -Y "'dhcp||arp'"
c2 "$DC" "sudo dhclient -v eth0"
sleep 2
in2 "ping -c 2 -W 1 10.0.0.1 >/dev/null"; ping -c 2 -W 1 10.0.0.10 >/dev/null
sleep 3; shot 04_ws_dhcp_live
wsend; capend dhcp
c2 "ip -br -4 addr show eth0"
shot 05_dhclient

say "5. DHCP: Discover, Offer, Request, ACK"
F='Ethernet II|Internet Protocol|User Datagram|Message type|Client MAC address|Your \(client\) IP|Client IP address|Option: \(54\)|Option: \(50\)|Option: \(3\)|Option: \(1\)'
c1 "tshark -r $E/dhcp.pcap -Y 'dhcp.option.dhcp==1' -O dhcp 2>/dev/null | grep -E '$F' | head -8" "tshark -r dhcp.pcap -Y 'dhcp.option.dhcp==1' -O dhcp   (Discover)"
c1 "tshark -r $E/dhcp.pcap -Y 'dhcp.option.dhcp==2' -O dhcp 2>/dev/null | grep -E '$F' | head -9" "tshark -r dhcp.pcap -Y 'dhcp.option.dhcp==2' -O dhcp   (Offer)"
shot 06_dhcp_discover_offer
say "5. DHCP: Discover, Offer, Request, ACK"
c1 "tshark -r $E/dhcp.pcap -Y 'dhcp.option.dhcp==3' -O dhcp 2>/dev/null | grep -E '$F' | head -8" "tshark -r dhcp.pcap -Y 'dhcp.option.dhcp==3' -O dhcp   (Request)"
c1 "tshark -r $E/dhcp.pcap -Y 'dhcp.option.dhcp==5' -O dhcp 2>/dev/null | grep -E '$F' | head -9" "tshark -r dhcp.pcap -Y 'dhcp.option.dhcp==5' -O dhcp   (ACK)"
shot 07_dhcp_request_ack

say "6. Шлюз, IP-адреса PC2 і ping"
c2 "route -n"
c1 "tshark -r $E/dhcp.pcap -Y arp 2>/dev/null" "tshark -r dhcp.pcap -Y arp   (IP-адреса PC2 з ARP)"
c1 "ping -c 3 10.0.0.10" "ping -c 3 10.0.0.10"
c2 "ping -c 2 8.8.8.8 | tail -2" "ping -c 2 8.8.8.8   (вихід в Інтернет через NAT)"
shot 08_route_ping

# ================= 3. HTTP =================
say "7. Веб-сервер nginx на PC1"
c1 "systemctl restart nginx; systemctl is-active nginx; ss -ltn 'sport = :80'" "systemctl start nginx; ss -ltn 'sport = :80'"
shot 09_nginx

# сеанс HTTP: скорочена DHCP-сесія, ARP, TCP, HTTP
dhstop; ip neigh flush dev br-lab; ip -n pc2 neigh flush all
cap http
wsx -k -i br-lab -Y "'dhcp||arp||tcp.port==80'"
in2 "$DC" >/dev/null 2>&1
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
ip netns exec pc2 bash -c "mount -t cgroup2 cgroup2 /sys/fs/cgroup; exec setsid runuser -u $U -- env XDG_RUNTIME_DIR=/run/user/$UIDN DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$UIDN/bus DISPLAY=${DISPLAY:-:0} XAUTHORITY=$(XA) firefox --new-instance --profile $P http://10.0.0.1/" </dev/null >>$W/ff.log 2>&1 &
sleep 30; shot 10_browser
pkill -u "$U" firefox; sleep 4
shot 11_ws_http_live
wsend; capend http

say "8. HTTP-запит і відповідь (curl -v з PC2)"
cap http_curl "tcp port 80"
c2 "curl -s -v -o /dev/null http://10.0.0.1/" "curl -v http://10.0.0.1/"
capend http_curl
shot 12_curl

# ================= 4. FTP =================
say "9. FTP-сервер vsftpd на PC1"
c1 "grep -v '^#' /etc/vsftpd.conf" "cat /etc/vsftpd.conf"
c1 "systemctl restart vsftpd; systemctl is-active vsftpd; ss -ltn 'sport = :21'; ls -l /srv/ftp" "systemctl start vsftpd; ss -ltn 'sport = :21'; ls -l /srv/ftp"
shot 13_vsftpd

say "10. FTP-сесія: завантаження файлу з PC1 на PC2"
cap ftp "tcp port 21 or portrange 40000-40010"
c2 "curl -v ftp://10.0.0.1/lab6.txt 2>&1 | grep -v '^\*'" "curl -v ftp://10.0.0.1/lab6.txt"
capend ftp
shot 14_ftp_curl

# ================= 5. Аналіз по рівнях OSI =================
say "11. HTTP-сеанс у Wireshark"
N=$(tshark -r $E/http.pcap -Y http.request -T fields -e frame.number 2>/dev/null | head -1)
wsx -r $E/http.pcap -Y "'dhcp||arp||tcp.port==80'" -g ${N:-1}
shot 15_ws_http_layers; wsend
say "12. HTTP-сеанс curl: TCP-з'єднання від SYN до FIN"
c1 "tshark -r $E/http_curl.pcap 2>/dev/null | cut -c1-150" "tshark -r http_curl.pcap"
shot 16_http_tcp
say "13. HTTP: інкапсуляція запиту і відповіді"
c1 "tshark -r $E/http_curl.pcap -Y http.request -O http 2>/dev/null | grep -v '^ *\[' | cut -c1-150" "tshark -r http_curl.pcap -Y http.request -O http   (запит)"
c1 "tshark -r $E/http_curl.pcap -Y http.response -O http 2>/dev/null | grep -v '^ *\[' | head -16 | cut -c1-150" "tshark -r http_curl.pcap -Y http.response -O http   (відповідь)"
shot 17_http_layers
say "14. FTP-сеанс у Wireshark"
N=$(tshark -r $E/ftp.pcap -Y ftp-data -T fields -e frame.number 2>/dev/null | head -1)
wsx -r $E/ftp.pcap -g ${N:-1}
shot 18_ws_ftp; wsend
say "15. FTP: керуюче з'єднання і з'єднання даних"
c1 "tshark -r $E/ftp.pcap 2>/dev/null | cut -c1-140" "tshark -r ftp.pcap"
shot 19_ftp_list
say "16. FTP: інкапсуляція команди і даних"
c1 "tshark -r $E/ftp.pcap -q -z conv,tcp 2>/dev/null | sed -n '5,8p'" "tshark -r ftp.pcap -q -z conv,tcp"
c1 "tshark -r $E/ftp.pcap -Y 'ftp.request.command==RETR' -O ftp 2>/dev/null | grep -v '^ *\['" "tshark -r ftp.pcap -Y 'ftp.request.command==RETR' -O ftp"
c1 "tshark -r $E/ftp.pcap -Y ftp-data -O ftp-data 2>/dev/null | grep -v '^ *\['" "tshark -r ftp.pcap -Y ftp-data -O ftp-data"
shot 20_ftp_layers

chown -R $U: $E
for f in log.txt dhcp.pcap http.pcap http_curl.pcap ftp.pcap; do [ -f $E/$f ] && curl -s --max-time 60 -T "$E/$f" $H/up/$f >/dev/null; done
cp /etc/dhcp/dhcpd.conf.lab6bak /etc/dhcp/dhcpd.conf; cp /etc/vsftpd.conf.lab6bak /etc/vsftpd.conf
clear; echo "ГОТОВО. Копії файлів: $E"
