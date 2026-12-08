"""TC-01: UDP datagram loss at 10 Mbits/sec must not exceed 1 %."""
import re
import sys

from client import client, server_ip

RATE = '10M'          # bandwidth of the UDP stream
DURATION = '5'        # test duration, s
LOSS_MAX = 1.0        # allowed loss, %

# Server report: ... 0.009 ms 0/4252 (0%)
LOSS_RE = re.compile(r'(\d+)/\s*(\d+)\s+\((\d+(?:\.\d+)?)%\)')


def test_udp_loss():
    out, err = client(server_ip, '-u', '-b', RATE, '-t', DURATION)
    if err:
        print('[-] FAILED: client error (%s)' % err)
        return False
    found = LOSS_RE.findall(out)
    if not found or 'did not receive ack' in out:
        print('[-] FAILED: no server report, UDP server is not responding')
        return False
    lost, total, percent = int(found[-1][0]), int(found[-1][1]), float(found[-1][2])
    print('Datagrams sent: %d, lost: %d (%.2f %%), allowed: %.1f %%' % (total, lost, percent, LOSS_MAX))
    if percent <= LOSS_MAX:
        print('[+] PASSED: TC-01, UDP loss is within the limit')
        return True
    print('[-] FAILED: TC-01, UDP loss %.2f %% exceeds %.1f %%' % (percent, LOSS_MAX))
    return False


if __name__ == '__main__':
    sys.exit(0 if test_udp_loss() else 1)
