#!/usr/bin/env bash
# ============================================================================
# RDK X5 OpenWrt v0 镜像构建
# 运行环境：任意 Linux（WSL2 / Ubuntu / 板子自身），root 权限
#
#   bash tools/make-image.sh
#
# 产物：out/rdk-x5-openwrt-v0.img
#
# 原理：厂商 boot.scr 的启动参数是
#   root=/dev/mmcblk${devnum}p${devplist} rootfstype=ext4 rw rootwait
# root 指向「boot.scr 所在的那个分区」，内核 / DTB / boot.scr 都在该分区 /boot 下。
# 所以只替换 /boot 之外的用户态，并保留 /lib/modules 与 /lib/firmware。
#
# 依赖：仅 util-linux + coreutils + findutils + bash（不依赖 rsync / python）
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

VENDOR="${VENDOR_IMG:-out/vendor-desktop.img}"
OWRT="out/rpi-openwrt.img"
PROJ="$(pwd)"

log()  { printf '\033[36m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }
warn() { printf '\033[33m[WARN]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[31m[FAIL]\033[0m %s\n' "$*" >&2; exit 1; }
hr()   { printf '%s\n' "------------------------------------------------------"; }

[ "$(id -u)" -eq 0 ] || die "请用 root 运行：bash $0（WSL 里默认就是 root）"
[ -f "$VENDOR" ] || die "缺 $VENDOR"
[ -f "$OWRT" ]   || die "缺 $OWRT"
for c in mount umount od find cp mv du; do
  command -v "$c" >/dev/null 2>&1 || die "缺命令：$c"
done

# ---------------------------------------------------------------- 分区定位
# 输出 MBR 中「类型 0x83 且最大」分区的字节偏移
linux_part_offset() {
  local img="$1" best_off=0 best_sz=0 i typ start sz
  for i in 0 1 2 3; do
    typ=$(od -An -tu1 -j $((446 + 16 * i + 4)) -N1 "$img" | tr -d ' ')
    [ "${typ:-0}" = "131" ] || continue          # 0x83 = 131
    start=$(od -An -tu4 -j $((446 + 16 * i + 8))  -N4 "$img" | tr -d ' ')
    sz=$(od    -An -tu4 -j $((446 + 16 * i + 12)) -N4 "$img" | tr -d ' ')
    if [ "${sz:-0}" -gt "$best_sz" ]; then best_sz=$sz; best_off=$((start * 512)); fi
  done
  [ "$best_off" -gt 0 ] || die "在 $img 里没找到 Linux(0x83) 分区"
  echo "$best_off"
}

TMPROOT="$(mktemp -d)"
MT_V="$TMPROOT/target"; mkdir -p "$MT_V"
MT_O="$TMPROOT/source"; mkdir -p "$MT_O"
SAVE="$TMPROOT/save";   mkdir -p "$SAVE/lib"
M_V=""; M_O=""

cleanup() {
  set +e
  if [ -n "$M_V" ]; then mountpoint -q "$MT_V" && umount "$MT_V"; fi
  if [ -n "$M_O" ]; then mountpoint -q "$MT_O" && umount "$MT_O"; fi
  rm -rf "$TMPROOT"
}
trap cleanup EXIT

hr
log "1/8 定位并挂载厂商镜像的 rootfs 分区 ..."
OFF_V="$(linux_part_offset "$VENDOR")"
log "    偏移 $OFF_V ($((OFF_V / 1024 / 1024))MB)"
mount -o loop,offset="$OFF_V" "$VENDOR" "$MT_V" || die "挂载失败"
M_V=1

[ -f "$MT_V/boot/boot.scr" ] || die "p2 里没有 /boot/boot.scr，镜像结构不对"
[ -f "$MT_V/boot/Image" ]    || die "p2 里没有 /boot/Image，镜像结构不对"
log "    ok：/boot/Image $(du -h "$MT_V/boot/Image" | cut -f1)"

log "2/8 移出厂商 kernel / modules / firmware / boot ..."
mv "$MT_V/boot" "$SAVE/boot"
[ -d "$MT_V/lib/modules" ]  && mv "$MT_V/lib/modules"  "$SAVE/lib/modules"
[ -d "$MT_V/lib/firmware" ] && mv "$MT_V/lib/firmware" "$SAVE/lib/firmware"
if [ -d "$SAVE/lib/modules" ]; then
  KVER="$(ls "$SAVE/lib/modules" | head -1)"
  log "    内核模块：$KVER（$(du -sh "$SAVE/lib/modules" | cut -f1)）"
else
  warn "    没有 /lib/modules，WiFi 会不可用"
fi

log "3/8 清空目标分区 ..."
find "$MT_V" -mindepth 1 -maxdepth 1 -exec rm -rf {} +

log "4/8 挂载 OpenWrt 源镜像 ..."
OFF_O="$(linux_part_offset "$OWRT")"
mount -o loop,ro,offset="$OFF_O" "$OWRT" "$MT_O" || die "挂载 OpenWrt 镜像失败"
M_O=1

log "5/8 铺开 OpenWrt 用户态 ..."
cp -a "$MT_O"/. "$MT_V"/ || die "拷贝失败（磁盘空间？）"

log "6/8 回填厂商 boot / modules / firmware ..."
rm -rf "$MT_V/boot"
mv "$SAVE/boot" "$MT_V/boot"
mkdir -p "$MT_V/lib"
rm -rf "$MT_V/lib/modules" "$MT_V/lib/firmware"
[ -d "$SAVE/lib/modules" ]  && mv "$SAVE/lib/modules"  "$MT_V/lib/modules"
[ -d "$SAVE/lib/firmware" ] && mv "$SAVE/lib/firmware" "$MT_V/lib/firmware"

log "7/8 注入定制文件 + 固件 + iptables ..."
[ -d files ] && cp -a files/. "$MT_V"/
[ -d rootfs-extra ] && cp -a rootfs-extra/. "$MT_V"/
# 打过补丁的静态 netifd（禁止删桥 + ip 兜底）
if [ -f "$MT_V/sbin/netifd" ]; then
  chmod 0755 "$MT_V/sbin/netifd"
  log "    netifd: 已替换为补丁版（$(stat -c%s "$MT_V/sbin/netifd") 字节）"
fi

# iptables：静态编译的多调用二进制，不依赖任何 .so
if [ -f "$MT_V/usr/sbin/xtables-legacy-multi" ]; then
  chmod 0755 "$MT_V/usr/sbin/xtables-legacy-multi"
  for n in iptables iptables-save iptables-restore ip6tables ip6tables-save ip6tables-restore; do
    ln -sf xtables-legacy-multi "$MT_V/usr/sbin/$n"
  done
  log "    iptables: 静态二进制 + 6 个软链"
fi

# 一键切 WiFi 的小工具
if [ -f "$MT_V/usr/bin/wifi-connect" ]; then
  chmod 0755 "$MT_V/usr/bin/wifi-connect"
  log "    wifi-connect: 已注入"
fi

if [ -d vendor-firmware ]; then
  mkdir -p "$MT_V/vendor/etc/firmware"
  cp -a vendor-firmware/. "$MT_V/vendor/etc/firmware"/
  log "    /vendor/etc/firmware: $(ls "$MT_V/vendor/etc/firmware" | wc -l) 个文件"
else
  warn "    缺 vendor-firmware/ —— WiFi 起不来"
fi
mkdir -p "$MT_V/etc/rc.d"
# S08/S09 必须在首次 boot（S10boot 跑 uci-defaults）前就有链接，只能构建时创建
# 注意：rdk-sta 已退役（netifd 无线接管），绝不创建它的 rc.d 链接——
# 否则它的 udhcpc 会和 netifd 在 wan0 上抢地址（v9 冷启动实测踩过）
ln -sf ../init.d/rdk-crc      "$MT_V/etc/rc.d/S08rdk-crc"
ln -sf ../init.d/rdk-modules  "$MT_V/etc/rc.d/S09rdk-modules"
ln -sf ../init.d/rdk-firewall "$MT_V/etc/rc.d/S60rdk-firewall"
ln -sf ../init.d/rdk-lan      "$MT_V/etc/rc.d/S98rdk-lan"
ln -sf ../init.d/rdk-nat      "$MT_V/etc/rc.d/S99rdk-nat"
# STA+AP 都由 netifd 无线接管（/etc/config/wireless 的 wan_sta + ap 两个 iface）；
# wifi-rdk/rdk-sta 退役，不建 rc.d 链接（脚本保留作救援）
# /etc/config/wireless 由 files/ 注入（netifd 无线接管配置，见 HANDOFF），
# 不再删除；rpi 镜像的 brcmfmac 残留已被 files 版覆盖
for f in "$MT_V"/etc/init.d/* "$MT_V"/etc/uci-defaults/*; do
  [ -f "$f" ] && chmod 0755 "$f"
done

log "8/8 校验 ..."
FAIL=0
chk() { if [ -e "$2" ]; then printf '    ok   %s\n' "$1"; else printf '    MISS %s\n' "$1"; FAIL=1; fi; }
chk "/sbin/init"                  "$MT_V/sbin/init"
chk "/sbin/procd"                 "$MT_V/sbin/procd"
chk "/bin/busybox"                "$MT_V/bin/busybox"
chk "/boot/Image（厂商内核）"      "$MT_V/boot/Image"
chk "/boot/boot.scr"              "$MT_V/boot/boot.scr"
chk "/boot/hobot/x5-rdk-v1p0.dtb" "$MT_V/boot/hobot/x5-rdk-v1p0.dtb"
chk "/etc/config/network（注入）"  "$MT_V/etc/config/network"
chk "/etc/init.d/wifi-rdk（注入）" "$MT_V/etc/init.d/wifi-rdk"
chk "/etc/init.d/rdk-crc"          "$MT_V/etc/init.d/rdk-crc"
chk "/etc/rc.d/S08rdk-crc"         "$MT_V/etc/rc.d/S08rdk-crc"
chk "/etc/init.d/rdk-modules"      "$MT_V/etc/init.d/rdk-modules"
chk "/etc/rc.d/S09rdk-modules"     "$MT_V/etc/rc.d/S09rdk-modules"
chk "/etc/rc.d/S60rdk-firewall"    "$MT_V/etc/rc.d/S60rdk-firewall"
chk "/usr/sbin/iptables（静态）"    "$MT_V/usr/sbin/iptables"
chk "/etc/init.d/rdk-nat"          "$MT_V/etc/init.d/rdk-nat"
chk "/etc/rc.d/S99rdk-nat"         "$MT_V/etc/rc.d/S99rdk-nat"
chk "/vendor/etc/firmware（WiFi）" "$MT_V/vendor/etc/firmware/fw_patch_table_8800d80_u02.bin"
if find "$MT_V/lib/modules" -name 'aic8800*' -print -quit 2>/dev/null | grep -q .; then
  printf '    ok   aic8800 模块在位（WiFi 有戏）\n'
else
  warn "    没找到 aic8800 模块，WiFi 大概率起不来"
fi
[ "$FAIL" -eq 0 ] || die "校验没过，别烧"

sync
cleanup
trap - EXIT

hr
log "完成：$PROJ/$VENDOR"
log "大小：$(du -h "$VENDOR" | cut -f1)"
hr
cat <<'EOF'
下一步：
  1) Windows 用 balenaEtcher / Rufus 把镜像写入 SD 卡
  2) 串口 115200 盯着上电（root/88888888，密码已由 uci-defaults 烤入）
  3) LuCI 在 http://192.168.10.1（中文）；STA 上游 + RDK-X5-AP 下游均自动启动
  4) 换上游 WiFi：wifi-connect SSID 密码；无线状态：iw dev wan0 link
EOF
