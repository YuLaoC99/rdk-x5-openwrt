#!/bin/bash
# 发布前体检：只读挂载 rootfs 分区，检查版本特征与隐私残留
set -u
IMG=/home/xiaoc/rdk/out/release-candidate.img
M=/mnt/relcheck
mkdir -p "$M"
mountpoint -q "$M" && umount "$M"
mount -o loop,offset=272629760,ro "$IMG" "$M" || { echo "MOUNT_FAIL"; exit 1; }

echo "=== openwrt_release ==="; cat "$M/etc/openwrt_release" 2>/dev/null
echo "=== kernel ==="; ls "$M/lib/modules" 2>/dev/null
echo "=== 分区占用 ==="; df -h "$M" | tail -1
echo "=== init.d (rdk*) ==="; ls -l "$M/etc/init.d/" | grep -i rdk
echo "=== Docker 二进制 ==="; ls -l "$M/usr/bin/dockerd" "$M/usr/bin/docker" 2>&1 | head -4
echo "=== 中文语言包数量 ==="; ls "$M/usr/lib/lua/luci/i18n/" 2>/dev/null | grep -c zh-cn
echo "=== /etc/config/wireless ==="; cat "$M/etc/config/wireless" 2>/dev/null
echo "=== wpa_supplicant-rdk.conf ==="; cat "$M/etc/wpa_supplicant-rdk.conf" 2>/dev/null
echo "=== /etc/config/network ==="; cat "$M/etc/config/network" 2>/dev/null
echo "=== uci-defaults ==="; ls "$M/etc/uci-defaults/" 2>/dev/null
echo "=== root 口令哈希(截断) ==="; awk -F: '$1=="root"{print $1" len="length($2)" head="substr($2,1,12)}' "$M/etc/shadow"
echo "=== 其它账号 ==="; awk -F: '$3>=1000 && $3<65534 {print $1":"$3":"$7}' "$M/etc/passwd"
echo "=== netifd ==="; file "$M/sbin/netifd" 2>/dev/null; ls -l "$M/sbin/netifd"
echo "=== 隐私扫描: /root ==="; ls -la "$M/root" 2>/dev/null | head -20
echo "=== 隐私扫描: ssh/dropbear 密钥 ==="; ls -l "$M/etc/dropbear" 2>/dev/null; ls -l "$M/root/.ssh" 2>/dev/null; ls -l "$M/etc/ssh" 2>/dev/null | head
echo "=== 主机名 ==="; grep -E "hostname|description" "$M/etc/config/system" 2>/dev/null
echo "=== 文件总数 ==="; find "$M" -xdev | wc -l
echo "=== 固件里出现的 SSID 候选 ==="; grep -rhoE "^[[:space:]]*option ssid '[^']*'" "$M/etc/config/" 2>/dev/null | sort -u
echo "=== 是否有明文 psk ==="; grep -rhoE "option (key|password) '[^']*'" "$M/etc/config/" 2>/dev/null | sort -u | head

umount "$M"
echo "DONE"
