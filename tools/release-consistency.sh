#!/bin/bash
# 一致性核对：镜像内关键文件 sha256 + 引导分区清单 + 首启脚本
set -u
IMG=/home/xiaoc/rdk/out/release-candidate.img
P2=/mnt/relcheck2
P1=/mnt/relcheck1
mkdir -p "$P2" "$P1"
mountpoint -q "$P2" && umount "$P2"
mountpoint -q "$P1" && umount "$P1"

mount -o loop,offset=272629760,ro "$IMG" "$P2" || { echo "P2_MOUNT_FAIL"; exit 1; }
echo "=== SHA256 关键文件 ==="
for f in \
  etc/config/network etc/config/wireless etc/config/dhcp etc/config/system \
  etc/init.d/rdk-crc etc/init.d/rdk-modules etc/init.d/rdk-lan etc/init.d/rdk-nat \
  etc/init.d/rdk-sta etc/init.d/rdk-firewall etc/init.d/wifi-rdk \
  etc/uci-defaults/99-rdk-x5 usr/bin/wifi-connect \
  etc/dnsmasq.conf etc/config/uhttpd; do
  [ -f "$P2/$f" ] && sha256sum "$P2/$f" | sed "s#$P2/##" || echo "MISSING  $f"
done
echo "=== rc.d 启动序 ==="
ls "$P2/etc/rc.d/" 2>/dev/null | sort | tr '\n' ' '; echo
echo "=== 99-rdk-x5 内容 ==="
cat "$P2/etc/uci-defaults/99-rdk-x5" 2>/dev/null
umount "$P2"

echo "=== 引导分区 p1 (offset 4MiB) ==="
mount -o loop,offset=4194304,ro "$IMG" "$P1" && { ls -lh "$P1" | head -20; du -sh "$P1"; umount "$P1"; } || echo "P1_MOUNT_FAIL"
echo "DONE"
