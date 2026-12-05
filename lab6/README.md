# Лабораторна робота №6 — Інкапсуляція та декапсуляція на прикладі протоколу HTTP

Розподіл стеку протоколів за моделлю OSI для сеансу HTTP та аналіз сесії FTP.

## Оточення
- Ubuntu 22.04.5 LTS у VirtualBox, користувач `diana_siukalo@ubuntu-kpi`
- **PC1** — VM: DHCP-сервер (isc-dhcp-server), NAT (iptables), веб-сервер nginx, FTP-сервер vsftpd; `br-lab` `10.0.0.1/24`
- **PC2** — клієнт (мережевий простір імен `pc2`), `eth0` отримує адресу по DHCP, з'єднаний з PC1 через veth
- Wireshark, tshark, curl, w3m

## Запуск
```bash
sudo bash lab6.sh    # стенд, DHCP, NAT, ARP, HTTP (curl), FTP, аналіз по рівнях OSI
sudo bash lab6b.sh   # сеанс HTTP з браузера на PC2
```
Скрипти виводять команди та результати, зберігають захоплення трафіку в `~/lab6_out` і наприкінці прибирають стенд.

## Що зроблено
1. З'єднання PC1 і PC2, запуск DHCP-сервера, налаштування NAT
2. Отримання адреси PC2 (`dhclient`), аналіз DHCP Discover / Offer / Request / ACK
3. Шлюз за замовчуванням (`route -n`), IP-адреса PC2 з ARP, `ping`
4. Сеанс HTTP з браузера PC2 до nginx на PC1: скорочена DHCP-сесія, ARP, TCP, GET / 200 OK, FIN
5. Розподіл сеансу HTTP за рівнями моделі OSI, інкапсуляція запиту і відповіді
6. Сесія FTP на вибір: керуюче з'єднання (порт 21) і з'єднання даних (пасивний режим)

## Результати
| Перевірка | Результат |
|---|---|
| DHCP | PC2 отримав 10.0.0.10/24, шлюз 10.0.0.1 |
| ARP і ping | 10.0.0.10 is at 52:6b:21:ee:16:f0; ping 0 % втрат, NAT працює |
| HTTP | GET / → HTTP/1.1 200 OK (nginx), одне TCP-з'єднання SYN … FIN |
| FTP | RETR lab6.txt → 226 Transfer complete, два TCP-з'єднання (21 і 40006) |

## Файли
- `lab6.sh`, `lab6b.sh` — скрипти виконання
- `config/` — `dhcpd.conf`, `vsftpd.conf`, сторінка `index.html`
- `pcap/` — захоплення трафіку: `dhcp.pcap`, `http2.pcap` (браузер), `http_curl.pcap`, `ftp.pcap`
- `screenshots/` — скриншоти виконання
- `log.txt` — журнал виконання
- `Лаб6_HTTP_OSI_Сюкало_ІО-34.docx`, `.pdf` — звіт
