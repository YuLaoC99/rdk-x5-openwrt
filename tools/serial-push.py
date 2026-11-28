#!/usr/bin/env python3
"""把本地文本文件经串口用 heredoc 原样写到板子（TAB 自动转空格防补全键干扰）。

用法：
  python tools/serial-push.py <板子绝对路径> <本地文件>
"""
import sys
import time

import serial

REMOTE = sys.argv[1]
LOCAL = sys.argv[2]

ser = serial.Serial("COM6", 115200, timeout=0.3)


def read_for(seconds):
    buf = b""
    end = time.time() + seconds
    while time.time() < end:
        c = ser.read(4096)
        if c:
            buf += c
            end = time.time() + 0.4
    return buf.decode("utf-8", "replace")


def send(line, wait=0.4):
    ser.write((line + "\n").encode())
    return read_for(wait)


read_for(1.0)
send("cat > %s << 'RDKEOF'" % REMOTE, 0.6)
with open(LOCAL, "r", encoding="utf-8") as f:
    for raw in f.read().splitlines():
        send(raw.replace("\t", "    "), 0.25)
send("RDKEOF", 1.0)
out = send("chmod +x %s && wc -l %s" % (REMOTE, REMOTE), 2.0)
print(out)
send("md5sum %s" % REMOTE, 1.5)
print(read_for(1.5))
ser.close()
