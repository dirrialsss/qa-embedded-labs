import os
import subprocess
import time

import paramiko
import pytest

# Server data used for the SSH connection and starting the iperf server.
# An SSH key is used instead of a password, so the password is not stored in the code.
server_ip = '127.0.0.1'
username = 'diana_siukalo'
key_file = os.path.expanduser('~/.ssh/id_lab7')


@pytest.fixture(scope='function')
def server():
    """
    Connects to the server over SSH (paramiko) and starts the iperf server there.
    After the test (teardown, code after yield) stops the iperf server and closes the SSH connection.

    :return: error message from the server, if any
    """
    ssh = paramiko.SSHClient()
    ssh.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    ssh.connect(hostname=server_ip, username=username, key_filename=key_file, timeout=10)

    _, stdout, _ = ssh.exec_command(
        'pkill -x iperf; setsid nohup iperf -s > /tmp/iperf_server.log 2>&1 < /dev/null & '
        'sleep 1; pgrep -x iperf > /dev/null || cat /tmp/iperf_server.log')
    error = stdout.read().decode().strip()

    yield error

    ssh.exec_command('pkill -x iperf')[1].channel.recv_exit_status()
    ssh.close()


@pytest.fixture(scope='function')
def client(server):
    """
    Connects the iperf client to the server using subprocess.

    :param server: server fixture (the iperf server is already running)
    :return: output and error of the iperf client
    """
    time.sleep(0.5)
    command = ['iperf', '-c', server_ip, '-i', '1']
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    output, error = process.communicate(timeout=40)
    if process.returncode != 0 and not error.strip():
        error = output.strip() or 'iperf exited with code %d' % process.returncode
    return output, (server + '\n' + error).strip()
