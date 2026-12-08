# Лабораторна робота №7, частина 2 — Автоматизація тестування з Pytest

Фікстури сервера і клієнта iperf (`paramiko` + `subprocess`), окремий парсер і тест, який перевіряє `Transfer > 2 MBytes` і `Bitrate > 20 Mbits/sec` для кожного інтервалу.

## Оточення
- Ubuntu 22.04.5 LTS у VirtualBox, iperf 2.1.5, Python 3.10, pytest 9.2.0, paramiko 5.1.0
- сервер і клієнт на одній машині (`127.0.0.1`), доступ до сервера по SSH за ключем `~/.ssh/id_lab7`

## Файли
- `conftest.py` — фікстури `server` (SSH через paramiko, запуск `iperf -s`, teardown після `yield`: зупинка сервера і закриття SSH) і `client` (запуск `iperf -c -i 1` через subprocess)
- `parser.py` — `parse_iperf()`: список інтервалів, значення в MBytes і Mbits/sec
- `iperf_test.py` — тест TC-02 (клас `TestSuite`)
- `screenshots/` — скриншоти виконання
- `Лаб7_ч2_Pytest_Сюкало_ІО-34.docx`, `.pdf` — звіт

## Запуск
```bash
python3 -m venv venv && source venv/bin/activate
pip install -U pytest paramiko
sudo systemctl start ssh
ssh-keygen -q -t ed25519 -N '' -f ~/.ssh/id_lab7
cat ~/.ssh/id_lab7.pub >> ~/.ssh/authorized_keys
pytest -v -s iperf_test.py
```

## Результати
| Сценарій | Результат |
|---|---|
| Звичайна мережа | PASSED, 25,0 Гбіт/с, 12,62 с |
| `netem rate 10mbit` на lo | FAILED: Transfer 0,999 MBytes <= 2.0 → DR-02 |
| Порт 5001 закрито фаєрволом | FAILED: tcp connect failed: Connection refused |
