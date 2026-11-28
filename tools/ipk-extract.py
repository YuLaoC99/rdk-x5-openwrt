#!/usr/bin/env python3
"""把 OpenWrt ipk(arch:all 的语言包)解包并合并进 rootfs-extra/。

用法：
  python tools/ipk-extract.py <a.ipk> [b.ipk ...]   # 或不带参数，扫 build/luci-zh-cn/
"""
import glob
import os
import sys
import tarfile

OUT = "rootfs-extra"


def extract(ipk):
    with tarfile.open(ipk, "r:*") as outer:
        members = outer.getmembers()
        print(f"{os.path.basename(ipk)}: {members}")
        data = [m for m in members if os.path.basename(m.name).startswith("data.tar")]
        if not data:
            # 有的 ipk 直接就是文件系统树
            outer.extractall(OUT)
            print("  直接合并")
            return
        inner = data[0]
        with tarfile.open(fileobj=outer.extractfile(inner), mode=f"r:{inner.name.split('.')[-1]}") as tf:
            names = tf.getnames()
            tf.extractall(OUT)
            print(f"  -> {inner.name}: {names}")


def main():
    ipks = sys.argv[1:] or sorted(glob.glob("build/luci-zh-cn/*.ipk"))
    if not ipks:
        raise SystemExit("没有找到 ipk（默认路径 build/luci-zh-cn/）")
    for ipk in ipks:
        extract(ipk)
    print(f"\n合并完成 -> {OUT}/")
    for root, dirs, files in os.walk(os.path.join(OUT, "usr/lib/lua/luci/i18n") if os.path.isdir(os.path.join(OUT, "usr/lib/lua/luci/i18n")) else OUT):
        for f in files:
            p = os.path.join(root, f)
            if f.endswith(".lmo"):
                print(" ", p, os.path.getsize(p))


if __name__ == "__main__":
    main()
