#!/usr/bin/env python3
"""扫描镜像内的特征字符串，用于辨认构建版本（不挂载、纯字节流）。"""
import sys
import os

MARKERS = [
    (b"dockerd", "rev9 Docker 二进制"),
    (b"rdk-firewall", "v10 firewall 脚本"),
    (b"ax88179_178a.ko", "v10 USB 全量驱动"),
    (b"rdk-usb", "S97 USB 初始化"),
    (b"base.zh-cn.lmo", "v8 汉化包"),
    (b"wifi-connect", "v9 换 WiFi 工具"),
    (b"script_timeout", "rev7 CGI 超时改动"),
    (b"luci-app-dockerman", "rev9 dockerman"),
    (b"RDK-X5-AP", "AP SSID"),
    (b"rdk-firewall-ok", "自定义占位"),
]


def scan(path):
    size = os.path.getsize(path)
    counts = {m: 0 for m, _ in MARKERS}
    with open(path, "rb") as f:
        prev = b""
        while True:
            chunk = f.read(8 << 20)
            if not chunk:
                break
            buf = prev + chunk
            for m, _ in MARKERS:
                counts[m] += buf.count(m)
            prev = buf[-64:]
    print(f"== {os.path.basename(path)}  ({size/1e9:.2f} GB)")
    for m, desc in MARKERS:
        print(f"  {counts[m]:>5}  {m.decode():<22} {desc}")


if __name__ == "__main__":
    for p in sys.argv[1:]:
        scan(p)
