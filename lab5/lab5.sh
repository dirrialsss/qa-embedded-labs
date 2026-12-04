#!/bin/bash
# Лабораторна 5: тестування навантаження мережі (iperf, TCP/UDP). Запуск: sudo bash lab5.sh
# Сервер - VM (PC1, 10.0.0.1), клієнт - PC2 (10.0.0.10, мережевий простір імен).
[ "$(id -u)" = 0 ] || { echo "Запусти через sudo"; exit 1; }
H=http://10.0.2.2:8765; U=${SUDO_USER:-root}; W=/run/lab5; E=/home/$U/lab5_out
export LANG=C.UTF-8
UIDN=$(id -u "$U")
mkdir -p $W $E; chmod 755 $W
echo "### Встановлення iperf і gnuplot"
DEBIAN_FRONTEND=noninteractive apt-get -o DPkg::Lock::Timeout=600 install -y -qq iperf gnuplot >/dev/null || { echo "apt не спрацював"; exit 1; }

cleanup(){
  pkill -x iperf 2>/dev/null; pkill -x tcpdump 2>/dev/null; pkill -u "$U" -x wireshark 2>/dev/null; pkill -u "$U" gnuplot 2>/dev/null
  ip netns del pc2 2>/dev/null; ip link del br-lab 2>/dev/null; stty sane 2>/dev/null
}
trap cleanup EXIT
cleanup
ip link add br-lab type bridge; ip link set br-lab up; ip addr add 10.0.0.1/24 dev br-lab
ip netns add pc2; ip link add p-pc2 type veth peer name eth0 netns pc2
ip link set p-pc2 master br-lab up; ip -n pc2 link set lo up; ip -n pc2 link set eth0 up; ip -n pc2 addr add 10.0.0.10/24 dev eth0

say(){ clear; printf '\e[1;33m===== %s =====\e[0m\n\n' "$1"; echo "##### $1" >> $E/log.txt; }
c1(){ printf '\e[1;32m%s@%s (сервер)\e[0m$ %s\n' "$U" "$(hostname)" "${2:-$1}"; echo "SRV$ $1" >> $E/log.txt; bash -c "$1" 2>&1 | tee -a $E/log.txt; echo; }
c2(){ printf '\e[1;36mroot@pc2-client (клієнт)\e[0m# %s\n' "${2:-$1}"; echo "CLI# $1" >> $E/log.txt; ip netns exec pc2 bash -c "cd $E; $1" 2>&1 | tee -a $E/log.txt; echo; }
shot(){ stty sane 2>/dev/null; sleep 2; curl -s --max-time 40 -X POST $H/shot/$1 >/dev/null; sleep 1; }
srv(){ pkill -x iperf; sleep 1; setsid iperf $1 > $W/srv.log 2>&1 & sleep 1; }   # srv "-s" | "-s -u"
gui(){ XA=$(ls /run/user/$UIDN/.mutter-Xwaylandauth* /run/user/$UIDN/gdm/Xauthority 2>/dev/null | head -1)
       setsid runuser -u "$U" -- env XDG_RUNTIME_DIR=/run/user/$UIDN DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$UIDN/bus DISPLAY=${DISPLAY:-:0} XAUTHORITY=$XA bash -c "$1" </dev/null >>$W/gui.log 2>&1 & sleep ${2:-12}; }
wsr(){ C=/tmp/lab5ws; rm -rf $C; mkdir -p $C; printf 'gui.geometry_main_maximized: TRUE\n' > $C/recent; printf 'gui.update.enabled: FALSE\n' > $C/preferences; chown -R $U $C
       gui "WIRESHARK_CONFIG_DIR=$C wireshark -r $1 -Y $2" 25; }
wsend(){ pkill -u "$U" -x wireshark; sleep 2; stty sane 2>/dev/null; }
: > $E/log.txt

# ===================== TCP =====================
say "1. Підготовка: iperf, мережа сервер-клієнт"
printf '\e[1;32m%s@%s\e[0m$ whoami; hostname; date\n' "$U" "$(hostname)"; echo "$U"; hostname; date; echo
c1 "iperf -v"
c1 "ip -br -4 addr show br-lab"
c2 "ip -br -4 addr show eth0; ping -c 2 10.0.0.1 | tail -2"
shot 01_env

say "2. TCP: сервер iperf -s і клієнт iperf -c"
tcpdump -q -Z root -i br-lab -s 128 -c 300 -w $E/tcp.pcap tcp port 5001 >/dev/null 2>&1 & TP=$!; sleep 1
srv "-s"
c2 "iperf -c 10.0.0.1 -i 1"
sleep 2; kill $TP 2>/dev/null; wait $TP 2>/dev/null
c1 "cat $W/srv.log" "iperf -s"
shot 02_tcp
chown -R $U: $E; wsr $E/tcp.pcap tcp.port==5001
shot 03_ws_tcp; wsend
say "3. TCP: триходове рукостискання"
c1 "tshark -r $E/tcp.pcap -Y 'tcp.flags.syn==1 or (tcp.seq==1 and tcp.ack==1 and tcp.len==0)' 2>/dev/null | head -3" "tshark -r tcp.pcap (SYN, SYN-ACK, ACK)"
c1 "tshark -r $E/tcp.pcap 2>/dev/null | head -6" "tshark -r tcp.pcap -c 6"
shot 04_handshake

# ===================== UDP =====================
say "4. UDP: сервер iperf -s -u і клієнт iperf -c -u"
tcpdump -q -Z root -i br-lab -s 128 -c 200 -w $E/udp.pcap udp port 5001 >/dev/null 2>&1 & TP=$!; sleep 1
srv "-s -u"
c2 "iperf -c 10.0.0.1 -u -i 1"
sleep 2; kill $TP 2>/dev/null; wait $TP 2>/dev/null
c1 "cat $W/srv.log" "iperf -s -u"
shot 05_udp
chown -R $U: $E; wsr $E/udp.pcap udp.port==5001
shot 06_ws_udp; wsend

# ===================== MTBF =====================
say "5. MTBF-тест: bash-скрипт з iperf"
mkdir -p $E/mtbf; cat > $E/mtbf/bashTCP <<'S'
#!/bin/bash
print_usage() {
    echo "Usage: $0 ip_addr device"
}
if [ $# -ne 2 ]; then
    echo "Error: Too few arguments" >&2
    print_usage
    exit 1
fi
iperf -c $1 -i 1 -t 30 -f m | tee tcp_$2.txt
S
cat > $E/mtbf/plotTCP.gpi <<'S'
#!/usr/bin/gnuplot -persist

set xlabel "Time, sec"
set ylabel "Mbit/sec"
set grid

files = system("ls -1 *.txt")
phone(f) = substr(f, 5, strlen(f) - 4)

plot                                   \
    for [file in files] file           \
    using (int(column(3))):7           \
    every ::6::35                      \
    title phone(file)                  \
    with lines lw 2

pause mouse close
S
chmod +x $E/mtbf/bashTCP $E/mtbf/plotTCP.gpi; rm -f $E/mtbf/tcp_*.txt; chown -R $U: $E
srv "-s"
c1 "cat $E/mtbf/bashTCP" "cat bashTCP"
c2 "cd mtbf && ./bashTCP 10.0.0.1 10.0.0.10 | tail -8" "./bashTCP 10.0.0.1 10.0.0.10"
shot 07_mtbf
say "6. MTBF-тест: графік gnuplot"
c1 "cat $E/mtbf/plotTCP.gpi" "cat plotTCP.gpi"
c1 "ls -l $E/mtbf/" "ls -l"
chown -R $U: $E
gui "cd $E/mtbf && ./plotTCP.gpi" 8
shot 08_gnuplot
pkill -u "$U" gnuplot; sleep 1
runuser -u $U -- bash -c "cd $E/mtbf && grep -v pause plotTCP.gpi > /tmp/plot_png.gpi && timeout 30 gnuplot -e 'set terminal pngcairo size 1000,560 font \",12\"; set output \"tcp_plot.png\"' /tmp/plot_png.gpi" 2>/dev/null

# ===================== UDP навантаження =====================
say "7. UDP великими пакетами (навантаження на пам'ять)"
srv "-s -u"
c1 "free -m; top -bn1 | head -5 | tail -3" "free -m; top (до навантаження)"
ip netns exec pc2 iperf -c 10.0.0.1 -i 1 -t 30 -b 70G -l 65000 -u > $E/udp_big.txt 2>&1 &
CL=$!; sleep 15
c1 "free -m; top -bn1 -o %CPU | sed -n '1,5p;7,12p'" "free -m; top (під час навантаження)"
c2 "ping -c 2 -W 1 10.0.0.1 | tail -2" "ping 10.0.0.1 (сервер відповідає?)"
shot 09_udp_big_load
wait $CL
c2 "tail -6 udp_big.txt" "iperf -c 10.0.0.1 -i 1 -t 30 -b 70G -l 65000 -u"
shot 10_udp_big_result

say "8. UDP маленькими пакетами (навантаження на CPU)"
srv "-s -u"
ip netns exec pc2 iperf -c 10.0.0.1 -i 1 -t 30 -b 3G -l 1000 -u > $E/udp_small.txt 2>&1 &
CL=$!; sleep 15
c1 "free -m; top -bn1 -o %CPU | sed -n '1,5p;7,12p'" "free -m; top (під час навантаження)"
c2 "ping -c 2 -W 1 10.0.0.1 | tail -2" "ping 10.0.0.1 (сервер відповідає?)"
shot 11_udp_small_load
wait $CL
c2 "tail -6 udp_small.txt" "iperf -c 10.0.0.1 -i 1 -t 30 -b 3G -l 1000 -u"
shot 12_udp_small_result

chown -R $U: $E
cp $E/mtbf/* $E/ 2>/dev/null; for f in log.txt tcp_10.0.0.10.txt udp_big.txt udp_small.txt bashTCP plotTCP.gpi tcp_plot.png tcp.pcap udp.pcap; do [ -f $E/$f ] && curl -s --max-time 60 -T "$E/$f" $H/up/$f >/dev/null; done
clear; echo "ГОТОВО. Копії файлів: $E"
