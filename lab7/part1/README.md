# Лабораторна робота №7, частина 1 — Генерація мережного трафіку за допомогою iperf. Python для автоматизації тестування

Генерація TCP- і UDP-трафіку утилітою iperf, Python-скрипт для підключення клієнта до сервера через `subprocess` і розбору виводу через `re`, тест-кейс та його автоматизація.

## Оточення
- Ubuntu 22.04.5 LTS у VirtualBox, iperf 2.1.5, Python 3.10
- iperf-сервер і клієнт на одній машині (`127.0.0.1`)

## Файли
- `client.py` — функції `client()` (запуск `iperf -c` через `subprocess.Popen`, повертає вивід і помилку) і `parser()` (список усіх інтервалів, значення в MBytes і Mbits/sec); виводить інтервали з `Transfer > 2` і `Bitrate > 20`
- `udp_test.py` — автотест TC-01: втрати UDP-датаграм при 10 Мбіт/с не більше 1 %
- `screenshots/` — скриншоти виконання
- `Лаб7_ч1_iperf_Python_Сюкало_ІО-34.docx`, `.pdf` — звіт

## Запуск
```bash
iperf -s -D                  # TCP-сервер у фоні
python3 client.py            # клієнт, фільтр інтервалів
python3 client.py 10.0.2.99  # помилка: No route to host

iperf -s -u -D               # UDP-сервер у фоні
python3 udp_test.py          # TC-01
```

## Результати
| Перевірка | Результат |
|---|---|
| TCP, `iperf -c 127.0.0.1` | 23,8 ГБайт за 10 с, 20,5 Гбіт/с |
| UDP, `iperf -c 127.0.0.1 -u` | 1,05 Мбіт/с, втрат 0 з 895 |
| `client.py` | виведено інтервали з Transfer > 2 і Bitrate > 20 |
| Обробка помилок | No route to host, Connection refused |
| TC-01 (норма) | PASSED, втрати 0 % |
| TC-01 (`netem loss 5%`) | FAILED, втрати 5,10 % → DR-01 |
