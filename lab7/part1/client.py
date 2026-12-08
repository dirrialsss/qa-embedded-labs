import re
import subprocess
import sys

# IP address of the iperf server (started manually in another terminal: iperf -s)
server_ip = '127.0.0.1'

# Interval line of iperf: [  1] 0.0000-1.0000 sec  1.10 GBytes  9.42 Gbits/sec
REGEXP = re.compile(r'\[\s*\d+\]\s+(?P<interval>\d+\.\d+\s*-\s*\d+\.\d+)\s+sec\s+'
                    r'(?P<transfer>\d+(?:\.\d+)?)\s+(?P<t_unit>[KMG]?)Bytes\s+'
                    r'(?P<bitrate>\d+(?:\.\d+)?)\s+(?P<b_unit>[KMG]?)bits/sec')
# iperf chooses units itself (KBytes, MBytes, GBytes), so all values are converted to MBytes and Mbits/sec
BYTES_TO_MB = {'': 1 / 1024 ** 2, 'K': 1 / 1024, 'M': 1, 'G': 1024}
BITS_TO_MBIT = {'': 1e-6, 'K': 1e-3, 'M': 1, 'G': 1e3}


def client(server_ip, *args):
    """
    Connects the iperf client to the server using subprocess.Popen.

    :param server_ip: address of the iperf server
    :param args: additional iperf options (for example '-u', '-b', '10M')
    :return: output (stdout) and error (stderr) of the client
    """
    command = ['iperf', '-c', server_ip, '-i', '1', *args]
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    try:
        output, error = process.communicate(timeout=40)
    except subprocess.TimeoutExpired:
        process.kill()
        output, error = process.communicate()
        error += 'timeout: iperf did not finish in 40 s'
    if process.returncode != 0 and not error.strip():
        error = output.strip() or 'iperf exited with code %d' % process.returncode
    return output, error.strip()


def parser(output):
    """
    Parses the output of the iperf client.

    :return: list of all intervals, for example
             {'Interval': '1.0000-2.0000', 'Transfer': 1124.0, 'Bitrate': 9430.0}
             Transfer in MBytes, Bitrate in Mbits/sec
    """
    result = []
    for m in REGEXP.finditer(output):
        result.append({
            'Interval': m['interval'].replace(' ', ''),
            'Transfer': round(float(m['transfer']) * BYTES_TO_MB[m['t_unit']], 3),
            'Bitrate': round(float(m['bitrate']) * BITS_TO_MBIT[m['b_unit']], 3),
        })
    return result


if __name__ == '__main__':
    ip = sys.argv[1] if len(sys.argv) > 1 else server_ip
    result, error = client(ip)
    if error:
        print(error)
        sys.exit(1)
    # Print only the intervals where Transfer > 2 MBytes and Bitrate > 20 Mbits/sec
    for value in parser(result):
        if value['Transfer'] > 2 and value['Bitrate'] > 20:
            print(value)
