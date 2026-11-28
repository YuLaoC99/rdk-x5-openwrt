#!/usr/bin/env bash
# ============================================================================
# 缩小镜像里的 ext4 rootfs 分区，并截掉尾部空闲空间
#
# 用法（root，在 Linux VM 上跑）：
#   sudo bash tools/shrink-image.sh <image.img> [目标rootfs大小MiB，默认1024]
#
# 原理：
#   MBR (dos) 分区表，rootfs 是最后一个 0x83 分区，起始偏移不变，
#   只把 ext4 缩小（数据向分区头部收缩），然后截掉文件尾部、改 MBR 里的
#   p2 扇区数。FAT 引导分区（p1）与 rootfs 起始偏移都不动，
#   boot.scr 的 root=/dev/mmcblkXp2 依然有效。
#
# 注意：会原地改写 <image.img>！先自己备份。
# ============================================================================
set -euo pipefail

IMG="${1:?用法: shrink-image.sh <image.img> [目标MiB]}"
TARGET_MIB="${2:-1024}"

log()  { printf '\033[36m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }
die()  { printf '\033[31m[FAIL]\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "请用 root 运行"
[ -f "$IMG" ] || die "没有 $IMG"
for c in losetup e2fsck resize2fs truncate dd od; do
  command -v "$c" >/dev/null 2>&1 || die "缺命令：$c"
done

# ---- 读 MBR：找 0x83 分区（取最大），拿到起始扇区 / 大小 / 表项偏移
GPT=$(od -An -c -j 512 -N 8 "$IMG" | tr -d ' ')
[ "$GPT" = "EFIPART" ] && die "这是 GPT 分区表，本脚本只处理 MBR，请改用 gdisk"

FOUND=0
for i in 0 1 2 3; do
  E=$((446 + 16 * i))
  typ=$(od -An -tu1 -j $((E + 4)) -N1 "$IMG" | tr -d ' ')
  [ "${typ:-0}" = "131" ] || continue
  start=$(od -An -tu4 -j $((E + 8))  -N4 "$IMG" | tr -d ' ')
  sz=$(od    -An -tu4 -j $((E + 12)) -N4 "$IMG" | tr -d ' ')
  if [ "$FOUND" -eq 0 ] || [ "$sz" -gt "$BEST_SZ" ]; then
    BEST_SZ=$sz; BEST_START=$start; BEST_E=$E; FOUND=1
  fi
done
[ "$FOUND" -eq 1 ] || die "MBR 里没有 0x83 分区"

OFFSET=$((BEST_START * 512))
OLD_BYTES=$((BEST_SZ * 512))
TARGET_BYTES=$((TARGET_MIB * 1024 * 1024))
NEW_BYTES=$((OFFSET + TARGET_BYTES))
log "rootfs: 起始 $OFFSET 字节, 现 $((OLD_BYTES / 1024 / 1024))MiB -> 目标 ${TARGET_MIB}MiB"
log "新镜像大小: $NEW_BYTES 字节 ($((NEW_BYTES / 1024 / 1024))MiB)"

# ---- 挂 loop，检查 + 缩文件系统
LOOP=$(losetup --find --show --offset "$OFFSET" --sizelimit "$OLD_BYTES" "$IMG")
trap 'losetup -d "$LOOP" 2>/dev/null || true' EXIT
log "loop: $LOOP"

BS=$(tune2fs -l "$LOOP" | awk '/^Block size:/{print $3}')
MIN=$(resize2fs -P "$LOOP" | awk '{print $NF}')
TARGET_BLOCKS=$((TARGET_BYTES / BS))
log "fs: 块大小 $BS, 最小 $MIN 块, 目标 $TARGET_BLOCKS 块"
[ "$TARGET_BLOCKS" -gt "$MIN" ] || die "目标 ${TARGET_MIB}MiB 小于最小 $((MIN * BS / 1024 / 1024))MiB，加大目标"
[ "$TARGET_BLOCKS" -lt "$BEST_SZ" ] || die "目标不小于现分区，无需缩"

# -p = preen：自动做安全修复（目录优化等），遇到需人工干预的问题会失败退出
# 非交互环境（ssh 管道）下 -f 会因提问拒绝执行
e2fsck -fp "$LOOP"
resize2fs "$LOOP" "$TARGET_BLOCKS"
e2fsck -fp "$LOOP"
losetup -d "$LOOP"; trap - EXIT

# ---- 截掉尾部 + 修 MBR p2 扇区数
truncate -s "$NEW_BYTES" "$IMG"
NEW_SECT=$((TARGET_BYTES / 512))
b0=$((NEW_SECT & 255)); b1=$(((NEW_SECT >> 8) & 255))
b2=$(((NEW_SECT >> 16) & 255)); b3=$(((NEW_SECT >> 24) & 255))
printf "$(printf '\x%02x\x%02x\x%02x\x%02x' "$b0" "$b1" "$b2" "$b3")" \
  | dd of="$IMG" bs=1 seek=$((BEST_E + 12)) count=4 conv=notrunc 2>/dev/null
sync

# ---- 校验：分区表 + 能挂载 + 干净
log "校验 ..."
fdisk -l "$IMG" 2>/dev/null | tail -5
mkdir -p /tmp/shrink-check
mount -o ro,offset="$OFFSET" "$IMG" /tmp/shrink-check
df -h /tmp/shrink-check
[ -f /tmp/shrink-check/boot/boot.scr ] || die "/boot/boot.scr 丢了"
[ -f /tmp/shrink-check/boot/Image ]    || die "/boot/Image 丢了"
umount /tmp/shrink-check

log "完成：$IMG ($((NEW_BYTES / 1024 / 1024))MiB)"
