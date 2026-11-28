#!/bin/bash
# Лабораторна 4: NAT (iptables), DNS, troubleshooting. Запуск: sudo bash lab4.sh
# PC1 - VM (DHCP-сервер + NAT-маршрутизатор), PC2 - клієнт (мережевий простір імен).
[ "$(id -u)" = 0 ] || { echo "Запусти через sudo"; exit 1; }
H=http://10.0.2.2:8765; U=${SUDO_USER:-root}; W=/run/lab4; E=/home/$U/lab4_out
WAN=enp0s3; LAN=br-lab; NET=10.0.0.0/24
export LANG=C.UTF-8
UIDN=$(id -u "$U")
mkdir -p $W/hooks $W/nohooks $E /etc/netns/pc2; chmod 755 $W $W/hooks $W/nohooks
command -v nslookup >/dev/null || apt-get install -y dnsutils >/dev/null 2>&1

OLDFWD=$(sysctl -n net.ipv4.ip_forward)
iptables-save > $E/iptables_before.rules
[ -f /etc/dhcp/dhcpd.conf.lab4bak ] || cp /etc/dhcp/dhcpd.conf /etc/dhcp/dhcpd.conf.lab4bak
DNS=$(resolvectl dns $WAN 2>/dev/null | awk '{print $NF}'); [ -n "$DNS" ] || DNS=8.8.8.8

cleanup(){
  systemctl stop isc-dhcp-server 2>/dev/null; systemctl disable isc-dhcp-server >/dev/null 2>&1
  pkill -x tcpdump 2>/dev/null; pkill -u "$U" -x wireshark 2>/dev/null; pkill -f dhclient-lab4 2>/dev/null
  ip netns del pc2 2>/dev/null; ip link del br-lab 2>/dev/null; rm -rf /etc/netns/pc2
  iptables -t nat -F; iptables-restore < $E/iptables_before.rules
  sysctl -qw net.ipv4.ip_forward=$OLDFWD; stty sane 2>/dev/null
}
trap cleanup EXIT
ip netns del pc2 2>/dev/null; ip link del br-lab 2>/dev/null; pkill -f dhclient-lab4 2>/dev/null

# --- стенд: міст br-lab (LAN) і клієнт PC2
ip link add br-lab type bridge; ip link set br-lab up; ip addr add 10.0.0.1/24 dev br-lab
ip netns add pc2; ip link add p-pc2 type veth peer name eth0 netns pc2
ip link set p-pc2 master br-lab up; ip -n pc2 link set lo up; ip -n pc2 link set eth0 up
: > /etc/netns/pc2/resolv.conf
# DNS, отриманий по DHCP, записується в resolv.conf клієнта PC2
echo 'make_resolv_conf(){ : > /run/lab4/resolv.new; for ns in $new_domain_name_servers; do echo "nameserver $ns" >> /run/lab4/resolv.new; done; cat /run/lab4/resolv.new > /etc/resolv.conf; }' > $W/hooks/zz
cat > /etc/dhcp/dhclient-lab4.conf <<'C'
send host-name = gethostname();
request subnet-mask, broadcast-address, routers, domain-name, domain-name-servers;
timeout 20;
C
conf(){ # conf <dns>
cat > /etc/dhcp/dhcpd.conf <<C
authoritative;
default-lease-time 600;
max-lease-time 7200;
option subnet-mask 255.255.255.0;
option broadcast-address 10.0.0.255;
option routers 10.0.0.1;
option domain-name-servers $1;
option domain-name "mydomain.example";

subnet 10.0.0.0 netmask 255.255.255.0 {
  range 10.0.0.10 10.0.0.20;
}
C
}
echo 'INTERFACESv4="br-lab"' > /etc/default/isc-dhcp-server; echo 'INTERFACESv6=""' >> /etc/default/isc-dhcp-server
conf "$DNS, 8.8.8.8"; : > /var/lib/dhcp/dhcpd.leases; systemctl restart isc-dhcp-server

say(){ clear; printf '\e[1;33m===== %s =====\e[0m\n\n' "$1"; echo "##### $1" >> $E/dr2_log.txt; }
c1(){ printf '\e[1;32m%s@%s (PC1)\e[0m$ sudo %s\n' "$U" "$(hostname)" "$1"; echo "PC1# $1" >> $E/dr2_log.txt; bash -c "$1" 2>&1 | tee -a $E/dr2_log.txt; echo; }
in2(){ ip netns exec pc2 unshare -u -m bash -c 'hostname pc2-client; mount --bind /run/lab4/hooks /etc/dhcp/dhclient-enter-hooks.d; mount --bind /run/lab4/nohooks /etc/dhcp/dhclient-exit-hooks.d; '"$1"; }
c2(){ printf '\e[1;36mroot@pc2-client (PC2)\e[0m# %s\n' "${2:-$1}"; echo "PC2# $1" >> $E/dr2_log.txt; in2 "$1" 2>&1 | tee -a $E/dr2_log.txt; echo; }
shot(){ stty sane 2>/dev/null; sleep 2; curl -s --max-time 40 -X POST $H/shot/$1 >/dev/null; sleep 1; }
cap(){ tcpdump -q -i $1 -Z root -w $E/$2.pcap $3 >/dev/null 2>&1 & echo $! > $W/tp_$2; sleep 1; }
capend(){ sleep 1; kill $(cat $W/tp_$1) 2>/dev/null; sleep 1; chown $U: $E/*.pcap; }
wsx(){ # wsx <аргументи wireshark>
  C=/tmp/lab4ws; rm -rf $C; mkdir -p $C
  printf 'gui.geometry_main_maximized: TRUE\n' > $C/recent; printf 'gui.update.enabled: FALSE\n' > $C/preferences; chown -R $U $C
  XA=$(ls /run/user/$UIDN/.mutter-Xwaylandauth* /run/user/$UIDN/gdm/Xauthority 2>/dev/null | head -1)
  setsid runuser -u "$U" -- env XDG_RUNTIME_DIR=/run/user/$UIDN DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$UIDN/bus sg wireshark -c "env WIRESHARK_CONFIG_DIR=$C DISPLAY=${DISPLAY:-:0} XAUTHORITY=$XA wireshark $*" </dev/null >>/tmp/lab4ws.log 2>&1 &
  sleep 12
}
wsend(){ pkill -u "$U" -x wireshark; sleep 2; stty sane 2>/dev/null; }
DC='dhclient -1 -v -cf /etc/dhcp/dhclient-lab4.conf -lf /var/lib/dhcp/dhclient-lab4.leases -pf /run/dhclient-lab4.pid eth0'
getip(){ pkill -f dhclient-lab4; sleep 1; rm -f /var/lib/dhcp/dhclient-lab4.leases; in2 "ip addr flush dev eth0"; }
: > $E/dr2_log.txt
iptables -t nat -F; iptables -t nat -A POSTROUTING -o $WAN -s $NET -j MASQUERADE; sysctl -qw net.ipv4.ip_forward=1

say "DR-02. Неправильний DNS-сервер у dhcpd.conf"
conf "10.0.0.53"
c1 "grep domain-name-servers /etc/dhcp/dhcpd.conf"
c1 "systemctl restart isc-dhcp-server; systemctl is-active isc-dhcp-server"
getip; c2 "$DC 2>&1 | grep -E 'DHCPACK|bound'" "dhclient -v eth0"
c2 "cat /etc/resolv.conf"
c2 "ping -c 2 -W 1 8.8.8.8"
cap br-lab dr2_dns "udp port 53 or arp"
c2 "ping -c 2 google.com"
capend dr2_dns
c2 "ping -c 2 -W 1 10.0.0.53"
shot 18_dr2
wsx -r $E/dr2_dns.pcap -Y "dns or arp"
shot 18b_ws_dr2; wsend
say "DR-02. Виправлення"
conf "$DNS, 8.8.8.8"
c1 "grep domain-name-servers /etc/dhcp/dhcpd.conf"
c1 "systemctl restart isc-dhcp-server"
getip; c2 "$DC 2>&1 | grep -E 'DHCPACK|bound'" "dhclient -v eth0"
c2 "cat /etc/resolv.conf"; c2 "ping -c 2 google.com"
shot 19_dr2_fixed
cp /etc/dhcp/dhcpd.conf $E/dhcpd.conf; chown -R $U: $E
for f in dr2_log.txt dr2_dns.pcap dhcpd.conf; do curl -s --max-time 30 -T "$E/$f" $H/up/$f >/dev/null; done
clear; echo "ГОТОВО. Копії файлів: $E"
