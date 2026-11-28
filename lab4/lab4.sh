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

say(){ clear; printf '\e[1;33m===== %s =====\e[0m\n\n' "$1"; echo "##### $1" >> $E/log.txt; }
c1(){ printf '\e[1;32m%s@%s (PC1)\e[0m$ sudo %s\n' "$U" "$(hostname)" "$1"; echo "PC1# $1" >> $E/log.txt; bash -c "$1" 2>&1 | tee -a $E/log.txt; echo; }
in2(){ ip netns exec pc2 unshare -u -m bash -c 'hostname pc2-client; mount --bind /run/lab4/hooks /etc/dhcp/dhclient-enter-hooks.d; mount --bind /run/lab4/nohooks /etc/dhcp/dhclient-exit-hooks.d; '"$1"; }
c2(){ printf '\e[1;36mroot@pc2-client (PC2)\e[0m# %s\n' "${2:-$1}"; echo "PC2# $1" >> $E/log.txt; in2 "$1" 2>&1 | tee -a $E/log.txt; echo; }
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
: > $E/log.txt

# ================= NAT =================
say "1. Мережеві інтерфейси PC1 та клієнт PC2"
printf '\e[1;32m%s@%s (PC1)\e[0m$ whoami; hostname; date\n' "$U" "$(hostname)"; echo "$U"; hostname; date; echo
c1 "ip -br -4 addr"
c2 "$DC" "dhclient -v eth0"
c2 "ip -br -4 addr show eth0; cat /etc/resolv.conf"
shot 01_env

say "2. Поточні правила iptables"
c1 "iptables -L"; c1 "iptables -t nat -L"; shot 02_rules_before

say "3. Очищення таблиць і маршрутизація в ядрі"
c1 "iptables -F"; c1 "iptables --table nat -F"
c1 "sysctl -w net.ipv4.ip_forward=0 >/dev/null; cat /proc/sys/net/ipv4/ip_forward"
c2 "ping -c 2 -W 1 8.8.8.8"
c1 "sysctl -w net.ipv4.ip_forward=1"
c1 "grep -q '^net.ipv4.conf.all.forwarding=1' /etc/sysctl.conf || echo 'net.ipv4.conf.all.forwarding=1' >> /etc/sysctl.conf; grep forwarding=1 /etc/sysctl.conf"
shot 03_forward

say "4. Без NAT: пакети PC2 виходять із приватною адресою"
cap $WAN wan_nonat icmp; cap br-lab lan_nonat icmp
c2 "ping -c 3 -W 1 8.8.8.8"
capend wan_nonat; capend lan_nonat
c1 "tshark -r $E/wan_nonat.pcap -T fields -e frame.number -e ip.src -e ip.dst -e _ws.col.Info 2>/dev/null"
shot 04_no_nat

say "5. Правило NAT (MASQUERADE)"
c1 "iptables -t nat -A POSTROUTING -o $WAN -s $NET -j MASQUERADE"
c1 "iptables --table nat --list"
c1 "iptables -t nat -L POSTROUTING -n -v --line-numbers"
shot 05_nat_rule

say "6. Збереження правил iptables"
c1 "iptables-save > /etc/iptables.rules; cat /etc/iptables.rules | grep -vE '^#'"
c1 "iptables -t nat -F; iptables -t nat -L POSTROUTING -n"
c1 "iptables-restore < /etc/iptables.rules; iptables -t nat -L POSTROUTING -n"
c1 "ls /etc/network/interfaces 2>&1; networkctl list 2>/dev/null | head -3; nmcli -t -f RUNNING general"
shot 06_save

say "7. Перевірка NAT: ping google.com з PC2"
cap br-lab nat_lan "icmp or udp port 53"; cap $WAN nat_wan "icmp or udp port 53"
wsx -k -i br-lab -Y icmp
c2 "ping -c 4 google.com"
sleep 2; shot 07_ws_lan; wsend
capend nat_lan; capend nat_wan
c1 "iptables -t nat -L POSTROUTING -n -v"
shot 08_ping_google
wsx -r $E/nat_wan.pcap -Y icmp
shot 09_ws_wan; wsend
say "8. Трансляція адрес: LAN і WAN"
c1 "tshark -r $E/nat_lan.pcap -Y 'icmp.type==8' -T fields -e ip.src -e ip.dst -e icmp.seq 2>/dev/null | head -4"
c1 "tshark -r $E/nat_wan.pcap -Y 'icmp.type==8' -T fields -e ip.src -e ip.dst -e icmp.seq 2>/dev/null | head -4"
c1 "conntrack -L 2>/dev/null | grep -m3 10.0.0 || grep -m3 10.0.0 /proc/net/nf_conntrack 2>/dev/null || echo 'conntrack: немає утиліти'"
shot 10_translation

# ================= TROUBLESHOOTING =================
say "TS1. Локальний зв'язок PC1 <-> PC2 та ARP"
ip neigh flush dev br-lab; in2 "ip neigh flush dev eth0"
cap br-lab ts_arp "arp or icmp"
c1 "ping -c 2 10.0.0.10"; c2 "ping -c 2 10.0.0.1"
capend ts_arp
c1 "tshark -r $E/ts_arp.pcap -Y arp 2>/dev/null"
shot 11_ts_local
wsx -r $E/ts_arp.pcap -Y arp
shot 12_ws_arp; wsend

say "TS2-TS3. Доступ PC1 до Інтернету і таблиці маршрутизації"
c1 "ping -c 2 google.com"; c1 "route -n"; c2 "route -n"
shot 13_ts_route

say "TS4-TS6. dhcpd.conf, стан сервера, правила NAT"
c1 "grep -E 'routers|domain-name-servers|range' /etc/dhcp/dhcpd.conf"
c1 "systemctl is-active isc-dhcp-server; systemctl status isc-dhcp-server --no-pager | sed -n '3p'"
c1 "iptables -t nat -S POSTROUTING"
shot 14_ts_dhcp_nat

say "TS7-TS8. Зв'язок PC2 з DNS, повторне отримання адреси"
c2 "ping -c 2 $DNS"; c2 "nslookup google.com | tail -3"
getip; c2 "$DC" "dhclient -v eth0"; c2 "ip -br -4 addr show eth0"
shot 15_ts_dns

# ================= ДЕФЕКТИ =================
say "DR-01. Правило NAT з чужим інтерфейсом (wlp2s0)"
iptables -t nat -F
c1 "iptables -t nat -A POSTROUTING -o wlp2s0 -j MASQUERADE"
c1 "iptables -t nat -L POSTROUTING -n -v"
cap $WAN dr1_wan icmp
c2 "ping -c 3 -W 1 8.8.8.8"
capend dr1_wan
c1 "tshark -r $E/dr1_wan.pcap -T fields -e ip.src -e ip.dst -e _ws.col.Info 2>/dev/null | head -4"
c1 "iptables -t nat -L POSTROUTING -n -v | tail -1"; c1 "ip -br link | awk '{print \$1}' | tr '\n' ' '; echo"
shot 16_dr1
say "DR-01. Виправлення"
iptables -t nat -F
c1 "iptables -t nat -A POSTROUTING -o $WAN -s $NET -j MASQUERADE"
c2 "ping -c 3 -W 1 8.8.8.8"
shot 17_dr1_fixed

say "DR-02. Неправильний DNS-сервер у dhcpd.conf"
conf "192.168.1.1"
c1 "grep domain-name-servers /etc/dhcp/dhcpd.conf"
c1 "systemctl restart isc-dhcp-server; systemctl is-active isc-dhcp-server"
getip; c2 "$DC 2>&1 | grep -E 'DHCPACK|bound'" "dhclient -v eth0"
c2 "cat /etc/resolv.conf"
c2 "ping -c 2 -W 1 8.8.8.8"
c2 "timeout 12 ping -c 2 google.com"
c2 "ping -c 2 -W 1 192.168.1.1"
shot 18_dr2
say "DR-02. Виправлення"
conf "$DNS, 8.8.8.8"
c1 "grep domain-name-servers /etc/dhcp/dhcpd.conf"
c1 "systemctl restart isc-dhcp-server"
getip; c2 "$DC 2>&1 | grep -E 'DHCPACK|bound'" "dhclient -v eth0"
c2 "cat /etc/resolv.conf"; c2 "ping -c 2 google.com"
shot 19_dr2_fixed

cp /etc/dhcp/dhcpd.conf $E/dhcpd.conf; cp /etc/iptables.rules $E/; chown -R $U: $E
for f in $E/*; do curl -s --max-time 30 -T "$f" $H/up/$(basename "$f") >/dev/null; done
clear; echo "ГОТОВО. Копії файлів: $E"
