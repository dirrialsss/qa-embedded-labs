# Import the module with the parser
from parser import parse_iperf

TRANSFER_MIN = 2.0    # MBytes per interval
BITRATE_MIN = 20.0    # Mbits/sec


class TestSuite:

    def test_iperf_client_connection(self, client):
        """
        TC-02: the client connects to the iperf server without errors, and for every interval
        Transfer > 2 MBytes and Bitrate > 20 Mbits/sec.

        :param client: client fixture - output and error of the iperf client
        """
        output, error = client
        print('\n > Received from fixture client is:\n' + output)

        assert not error, 'Connection to the server failed: %s' % error

        intervals = parse_iperf(output)
        assert intervals, 'No intervals in the iperf output'

        for value in intervals:
            assert value['Transfer'] > TRANSFER_MIN, \
                'Interval %s: Transfer %.3f MBytes <= %.1f' % (value['Interval'], value['Transfer'], TRANSFER_MIN)
            assert value['Bitrate'] > BITRATE_MIN, \
                'Interval %s: Bitrate %.3f Mbits/sec <= %.1f' % (value['Interval'], value['Bitrate'], BITRATE_MIN)
