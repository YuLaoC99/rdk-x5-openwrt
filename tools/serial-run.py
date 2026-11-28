#!/usr/bin/env python3
"""通过串口在板子上登录并执行一批命令（只读验证用）。

用法：
  python tools/serial-run.py                # 默认跑一组验证命令
  python tools/serial-run.py "cmd1" "cmd2"  # 自定义命令

板子：RDK X5，CH340 串口（COM 口自动探测 VID_1A86），115200 8N1。
登录：root / 88888888。
"""
import os
import sys
import time

import serial
import serial.tools.list_ports

BAUD = 115200
USER = "root"
PASS = os.environ.get("RDK_PASS", "88888888")

DEFAULT_CMDS = [
    "uname -a",
    "uptime",
    "ip -4 addr | grep inet",
    "ifstatus lan | head -8",
    "df -h /",
    "cat /proc/partitions | grep mmc",
    "mount | grep -E ' on / | on /boot'",
    "iptables -t nat -L POSTROUTING -n -v",
    "ping -c 2 -W 3 223.5.5.5",
    "iw dev | grep -w Interface",
    "ls /boot | head -8",
]


def find_com():
    for p in serial.tools.list_ports.comports():
        if "VID_1A86" in (p.hwid or "").upper() or "CH340" in (p.description or ""):
            return p.device
    # 枚举有时抽风，直接试探常见口
    import serial as _s
    for cand in ("COM6", "COM5"):
        try:
            s = _s.Serial(cand, BAUD, timeout=0.2)
            s.close()
            return cand
        except Exception:
            pass
    raise SystemExit("没找到 CH340 串口")


def read_for(ser, seconds):
    buf = b""
    end = time.time() + seconds
    while time.time() < end:
        chunk = ser.read(4096)
        if chunk:
            buf += chunk
            end = time.time() + 0.4  # 持续有输出就多等
    return buf.decode("utf-8", "replace")


def send(ser, line, wait=1.0):
    ser.write((line + "\n").encode())
    return read_for(ser, wait)


def main():
    # Windows 控制台（GBK）打印内核启动期的乱码字节会崩，容错输出
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(errors="replace")
    cmds = sys.argv[1:] or DEFAULT_CMDS
    port = find_com()
    print(f"[i] 串口 {port} @ {BAUD}")
    ser = serial.Serial(port, BAUD, timeout=0.3)
    try:
        # 唤醒 console
        ser.write(b"\n\n")
        first = read_for(ser, 2.0)
        print(first, end="")

        if "login:" in first:
            print(send(ser, USER, 1.0), end="")
            pw = send(ser, PASS, 2.0)
            print(pw, end="")
        elif "Password:" in first:
            print(send(ser, PASS, 2.0), end="")

        # 提示符确认
        probe = send(ser, "echo RDK-READY-$((1+1))", 1.5)
        print(probe, end="")
        if "RDK-READY-2" not in probe:
            print(send(ser, "\n", 2.0), end="")
        # 压掉内核 printk 刷屏（AIC 驱动调试输出），避免淹没命令输出
        print(send(ser, "dmesg -n 1", 0.8), end="")

        for c in cmds:
            print(f"\n--- $ {c}")
            print(send(ser, c, 2.5), end="")
    finally:
        ser.close()


if __name__ == "__main__":
    main()
