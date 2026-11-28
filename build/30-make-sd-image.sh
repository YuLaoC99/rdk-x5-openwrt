#!/usr/bin/env bash
# 官方 Ubuntu 整卡镜像 + OpenWrt rootfs → 写到 SD 卡
# 只替换 rootfs 分区内容，分区表与 boot 分区一个字节都不动。
#
# 用法:
#   ./30-make-sd-image.sh --src rdk-x5-ubuntu22-preinstalled-server-x.x.x-arm64.img \
#                         --dst /dev/sdb \
#                         --board-info ~/board-info.tar.gz
#   可选: --part /dev/sdb2   手动指定 rootfs 分区（自动探测不准时用）
source "$(dirname "$0")/00-env.sh"
require_linux
need lsblk partprobe rsync dd
require_root_or_sudo

SRC_IMG=""; DST_DEV=""; BOARD_TGZ=""; FORCE_PART=""; ASSUME_YES=0
while [ $# -gt 0 ]; do
  case "$1" in
    --src)        SRC_IMG="$2";   shift 2 ;;
    --dst)        DST_DEV="$2";   shift 2 ;;
    --board-info) BOARD_TGZ="$2"; shift 2 ;;
    --part)       FORCE_PART="$2"; shift 2 ;;
    --yes)        ASSUME_YES=1;   shift ;;
    -h|--help)    sed -n '2,9p' "$0"; exit 0 ;;
    *)            die "未知参数：$1" ;;
  esac
done

[ -n "$SRC_IMG" ]  || die "--src 官方镜像必填（.img，不是 .xz）"
[ -f "$SRC_IMG" ]  || die "找不到镜像：$SRC_IMG"
[ -b "$DST_DEV" ]  || die "--dst 必须是块设备，例如 /dev/sdb（用 lsblk 确认，别认错盘）"
[ -d "$OUT_DIR/rootfs" ] || die "先跑 10-build-rootfs.sh 生成 $OUT_DIR/rootfs"

SYS_DISK="$(lsblk -no PKNAME "$(findmnt -no SOURCE /)" 2>/dev/null | head -1 || true)"
if [ -n "$SYS_DISK" ] && [ "$SYS_DISK" = "$(basename "$DST_DEV")" ]; then
  die "$DST_DEV 是系统盘，拒绝执行"
fi

hr() { printf '%s\n' "------------------------------------------------------"; }
hr
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINT "$DST_DEV"
hr
echo "源镜像  : $SRC_IMG"
echo "目标设备: $DST_DEV   ← 整盘将被覆盖"
echo "rootfs  : $OUT_DIR/rootfs"
echo "板级信息: ${BOARD_TGZ:-（未提供，WiFi 模块不会带过去）}"
hr

if [ "$ASSUME_YES" -ne 1 ]; then
  printf '确认清空 %s 并写入？输入 YES：' "$DST_DEV"
  read -r ans
  [ "$ans" = "YES" ] || die "已取消"
fi

# ---------------------------------------------------------------- 1. 整卡写官方镜像
for p in "$DST_DEV"?*; do
  if [ -b "$p" ]; then sudo_run umount "$p" 2>/dev/null || true; fi
done

log "写入官方镜像（3-8 分钟）..."
sudo_run dd if="$SRC_IMG" of="$DST_DEV" bs=4M conv=fsync status=progress || die "dd 失败"
sudo_run sync
sudo_run partprobe "$DST_DEV" 2>/dev/null || true
sleep 2
sudo_run partprobe "$DST_DEV" 2>/dev/null || true
sleep 1

# ---------------------------------------------------------------- 2. 定位 rootfs 分区
if [ -n "$FORCE_PART" ]; then
  DEV="$FORCE_PART"
else
  ROOT_PART="$(largest_partition "$DST_DEV")"
  [ -n "$ROOT_PART" ] || die "没找到分区，partprobe 没生效？拔插读卡器重试"
  DEV="/dev/$ROOT_PART"
fi
[ -b "$DEV" ] || die "$DEV 不存在"
FSTYPE="$(lsblk -no FSTYPE "$DEV" | tr -d ' \n')"
[ "$FSTYPE" = "ext4" ] || die "$DEV 是 $FSTYPE 而不是 ext4 —— 布局可能变了，先 lsblk 看一眼"
log "rootfs 分区：$DEV ($(lsblk -no SIZE "$DEV"))"

# ---------------------------------------------------------------- 3. 挂载 + 校验
MNT="$(mktemp -d)"
cleanup() {
  sudo_run umount "$MNT" 2>/dev/null || true
  rmdir "$MNT" 2>/dev/null || true
}
trap cleanup EXIT

sudo_run mount "$DEV" "$MNT" || die "挂载 $DEV 失败"

# 擦之前先确认这真是 rootfs，不是 app/data 分区
if [ ! -d "$MNT/etc" ] || [ ! -d "$MNT/usr" ]; then
  die "$DEV 看着不像 rootfs（没有 /etc 或 /usr），用 --part 手动指定"
fi
log "分区内容确认：$(sudo_run ls "$MNT" | tr '\n' ' ')"

log "清空原 rootfs ..."
sudo_run find "$MNT" -mindepth 1 -maxdepth 1 -exec rm -rf {} +

log "同步 OpenWrt rootfs ..."
sudo_run rsync -aHAX --numeric-ids "$OUT_DIR/rootfs"/ "$MNT"/ || die "rsync 失败"

# ---------------------------------------------------------------- 4. 注入厂商内核模块与固件
if [ -n "$BOARD_TGZ" ]; then
  [ -f "$BOARD_TGZ" ] || die "找不到 $BOARD_TGZ"
  TMPD="$(mktemp -d)"
  log "注入厂商 /lib/modules 与 /lib/firmware ..."
  tar -xzf "$BOARD_TGZ" -C "$TMPD" || die "解压 board-info 失败"
  if [ -d "$TMPD/lib/modules" ]; then
    sudo_run mkdir -p "$MNT/lib/modules"
    sudo_run rsync -a "$TMPD/lib/modules/" "$MNT/lib/modules/" || warn "模块拷贝有告警"
  else
    warn "board-info 里没有 lib/modules，WiFi 大概率起不来"
  fi
  if [ -d "$TMPD/lib/firmware" ]; then
    sudo_run mkdir -p "$MNT/lib/firmware"
    sudo_run rsync -a "$TMPD/lib/firmware/" "$MNT/lib/firmware/" || warn "固件拷贝有告警"
  fi
  rm -rf "$TMPD"
fi

# ---------------------------------------------------------------- 5. 收尾
if [ ! -e "$MNT/sbin/init" ]; then
  warn "rootfs 里没有 /sbin/init —— 会 kernel panic"
fi
for f in "$MNT"/etc/init.d/* "$MNT"/etc/uci-defaults/*; do
  if [ -f "$f" ]; then sudo_run chmod 0755 "$f"; fi
done

echo
echo "=== 目标机 /etc/fstab（有指向不存在分区的条目就删掉）==="
sudo_run cat "$MNT/etc/fstab" 2>/dev/null || echo "(无 fstab)"
echo "=== 模块目录 ==="
sudo_run ls "$MNT/lib/modules/" 2>/dev/null || true
echo

sudo_run sync
cleanup
trap - EXIT

hr
log "写卡完成：$DST_DEV"
log "拔卡 → 插板 → 串口 115200 盯着上电"
warn "第一次起来先执行 passwd 改密码，再谈 SSH / LuCI"
