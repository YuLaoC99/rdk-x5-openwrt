#!/usr/bin/env bash
# 在 RDK X5 官方 Ubuntu 上运行（sudo ./20-collect-board-info.sh）
# 产物：/tmp/board-info.tar.gz —— 拿回 PC 给 30-make-sd-image.sh 用
set -u

PKG=/tmp/board-info-pkg
REPORT=/tmp/board-info-report.txt
OUT=/tmp/board-info.tar.gz
KVER="$(uname -r)"

rm -rf "$PKG"; mkdir -p "$PKG/lib/firmware"

{
  echo "=== date ===";            date
  echo "=== uname ===";           uname -a
  echo "=== version ===";         cat /etc/version 2>/dev/null; head -3 /etc/os-release 2>/dev/null
  echo "=== model ===";           cat /proc/device-tree/model 2>/dev/null; echo
  echo "=== compatible ===";      tr -d '\0' < /proc/device-tree/compatible 2>/dev/null; echo
  echo "=== cmdline ===";         cat /proc/cmdline
  echo "=== block ===";           lsblk -o NAME,SIZE,FSTYPE,LABEL,PARTLABEL,MOUNTPOINT
  echo "=== mounts ===";          mount | grep -E ' / | /boot| /app'
  echo "=== df ===";              df -h
  echo "=== kernel config ==="
  if [ -r /proc/config.gz ]; then
    zcat /proc/config.gz | grep -E 'CONFIG_(DEVTMPFS|DEVTMPFS_MOUNT|NF_TABLES|NF_NAT|IP_NF_IPTABLES|BRIDGE|VLAN_8021Q|CFG80211|MAC80211|CFG80211_WEXT|USB_NET|EXT4_FS|SQUASHFS|OVERLAY_FS)=' || true
  else
    echo "(no /proc/config.gz —— 厂商没开 CONFIG_IKCONFIG_PROC)"
  fi
  echo "=== modules loaded ===";  lsmod
  echo "=== module dir ===";      ls -la /lib/modules/ 2>/dev/null
  echo "=== module tree ===";     find "/lib/modules/$KVER" -name '*.ko*' 2>/dev/null | sed "s|/lib/modules/$KVER/||" | sort
  echo "=== wifi firmware ==="
  find /lib/firmware \( -iname '*aic*' -o -iname '*8800*' \) -maxdepth 4 2>/dev/null | head -50
  echo "=== wifi / bt services ==="
  systemctl list-unit-files 2>/dev/null | grep -iE 'wifi|wlan|aic|bluetooth|wpa' || true
  echo "=== modprobe / modules-load ==="
  cat /etc/modprobe.d/*.conf 2>/dev/null; cat /etc/modules-load.d/*.conf 2>/dev/null
  echo "=== iw dev ===";          command -v iw >/dev/null && iw dev 2>&1
  echo "=== iw phy (interface modes) ==="
  command -v iw >/dev/null && iw phy 2>&1
  echo "=== hostapd ===";         command -v hostapd >/dev/null && hostapd -v 2>&1
  echo "=== dmesg net ===";       dmesg 2>/dev/null | grep -iE 'aic|wlan|wifi|cfg80211|sdio|eth0' | tail -80
  echo "=== init / wifi scripts ==="
  ls -la /etc/init.d/ 2>/dev/null | head -30
  grep -rls 'aic8800' /etc /usr/local/bin /opt 2>/dev/null | head -20
} > "$REPORT" 2>&1

# 内核模块整目录（WiFi 的 .ko 就在里面）
if [ -d "/lib/modules/$KVER" ]; then
  cp -a "/lib/modules/$KVER" "$PKG/lib/modules_tmp" 2>/dev/null || true
  mkdir -p "$PKG/lib/modules"
  mv "$PKG/lib/modules_tmp" "$PKG/lib/modules/$KVER" 2>/dev/null || true
fi

# 只带 WiFi 相关固件 + 监管数据库，不搬整个 /lib/firmware
find /lib/firmware \( -iname '*aic*' -o -iname '*8800*' -o -name 'regulatory.db*' \) -maxdepth 4 -type f 2>/dev/null \
| while read -r f; do
    mkdir -p "$PKG$(dirname "$f")"
    cp -a "$f" "$PKG$f" 2>/dev/null || true
  done

cp -a "$REPORT" "$PKG/" 2>/dev/null || true
tar czf "$OUT" -C "$PKG" . 2>/dev/null

echo "------------------------------------------------------"
echo "已生成：$OUT  ($(du -h "$OUT" 2>/dev/null | cut -f1))"
echo "拿回 PC：scp sunrise@192.168.127.10:$OUT ./"
echo "------------------------------------------------------"
echo "自查两个关键结论："
echo "  1) grep -A20 'interface modes' $REPORT   → 有没有 * AP"
echo "  2) grep NF_TABLES $REPORT                → 有没有 =y（决定能不能 NAT）"
