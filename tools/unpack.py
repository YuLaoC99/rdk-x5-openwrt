#!/usr/bin/env python3
"""把 .xz / .gz 解压成原始 .img，流式写盘，适配 32 位 Python。"""
import sys, lzma, gzip, time

src, dst = sys.argv[1], sys.argv[2]
t0 = time.time()
n = 0
opener = lzma.open if src.endswith(".xz") else gzip.open
with opener(src, "rb") as f, open(dst, "wb") as o:
    while True:
        buf = f.read(8 << 20)
        if not buf:
            break
        o.write(buf)
        n += len(buf)
        if n % (512 << 20) < (8 << 20):
            print("  %.1f GiB" % (n / 2**30), flush=True)
print("OK %s  %.2f GiB  %.0fs" % (dst, n / 2**30, time.time() - t0))
