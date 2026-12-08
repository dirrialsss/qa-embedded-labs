import re

"""
Parser of the iperf client output. The regular expression keeps only the lines with traffic:
[  1] 0.0000-1.0000 sec  1.10 GBytes  9.42 Gbits/sec
iperf chooses units itself (KBytes, MBytes, GBytes), so values are converted to MBytes and Mbits/sec.
"""
REGEXP = re.compile(r'\[\s*\d+\]\s+(?P<interval>\d+\.\d+\s*-\s*\d+\.\d+)\s+sec\s+'
                    r'(?P<transfer>\d+(?:\.\d+)?)\s+(?P<t_unit>[KMG]?)Bytes\s+'
                    r'(?P<bitrate>\d+(?:\.\d+)?)\s+(?P<b_unit>[KMG]?)bits/sec')
KEYS = ('Interval', 'Transfer', 'Bitrate')
BYTES_TO_MB = {'': 1 / 1024 ** 2, 'K': 1 / 1024, 'M': 1, 'G': 1024}
BITS_TO_MBIT = {'': 1e-6, 'K': 1e-3, 'M': 1, 'G': 1e3}


def parse_iperf(output):
    """
    :param output: output of the iperf client
    :return: list of intervals {'Interval': '1.0000-2.0000', 'Transfer': MBytes, 'Bitrate': Mbits/sec}
    """
    result = []
    for m in REGEXP.finditer(output):
        values = (m['interval'].replace(' ', ''),
                  round(float(m['transfer']) * BYTES_TO_MB[m['t_unit']], 3),
                  round(float(m['bitrate']) * BITS_TO_MBIT[m['b_unit']], 3))
        result.append(dict(zip(KEYS, values)))
    return result
