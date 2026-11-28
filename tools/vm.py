#!/usr/bin/env python3
"""通过 SSH 在虚拟机上执行命令 / 传输文件。

用法：
  python tools/vm.py run  "命令"
  python tools/vm.py sudo "命令"
  python tools/vm.py put  <本地路径> <远程路径>
  python tools/vm.py get  <远程路径> <本地路径>

凭据来自环境变量 VM_HOST / VM_USER / VM_PASS。
"""
import os
import shlex
import sys

import paramiko

HOST = os.environ.get("VM_HOST", "192.168.182.129")
USER = os.environ.get("VM_USER", "xiaoc")
PASS = os.environ.get("VM_PASS", "")


def connect():
    cli = paramiko.SSHClient()
    cli.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    cli.connect(HOST, username=USER, password=PASS, timeout=20,
                look_for_keys=False, allow_agent=False,
                banner_timeout=30, auth_timeout=30)
    return cli


def run(cmd, as_root=False, timeout=3600):
    cli = connect()
    try:
        if as_root:
            full = "sudo -S -p '' sh -c " + shlex.quote(cmd)
        else:
            full = "sh -c " + shlex.quote(cmd)
        stdin, stdout, stderr = cli.exec_command(full, timeout=timeout, get_pty=as_root)
        if as_root:
            stdin.write(PASS + "\n")
            stdin.flush()
        out = stdout.read().decode("utf-8", "replace")
        err = stderr.read().decode("utf-8", "replace")
        rc = stdout.channel.recv_exit_status()
        return rc, out, err
    finally:
        cli.close()


def sftp_put(local, remote):
    cli = connect()
    try:
        sftp = cli.open_sftp()
        sftp.put(local, remote)
        sftp.close()
    finally:
        cli.close()


def sftp_get(remote, local):
    cli = connect()
    try:
        sftp = cli.open_sftp()
        sftp.get(remote, local)
        sftp.close()
    finally:
        cli.close()


def main():
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(1)
    action = sys.argv[1]
    if action in ("run", "sudo"):
        rc, out, err = run(sys.argv[2], as_root=(action == "sudo"))
        sys.stdout.write(out)
        if err.strip():
            sys.stderr.write("\n[stderr]\n" + err)
        sys.exit(rc)
    elif action == "put":
        sftp_put(sys.argv[2], sys.argv[3])
        print("put ok:", sys.argv[3])
    elif action == "get":
        sftp_get(sys.argv[2], sys.argv[3])
        print("get ok:", sys.argv[3])
    else:
        print(__doc__)
        sys.exit(1)


if __name__ == "__main__":
    main()
