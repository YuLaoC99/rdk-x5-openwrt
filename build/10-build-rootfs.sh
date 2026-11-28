#!/usr/bin/env bash
# 用 OpenWrt ImageBuilder 产出适配厂商内核的 rootfs 目录（out/rootfs/）
# 用法: ./10-build-rootfs.sh
#       OWRT_VER=24.10.2 ./10-build-rootfs.sh     # 指定版本
#       PKGS="luci-ssl ..." ./10-build-rootfs.sh  # 覆盖包清单
source "$(dirname "$0")/00-env.sh"
require_linux
need curl tar make rsync gzip
require_root_or_sudo

OWRT_SERIES="${OWRT_SERIES:-24.10}"
PROFILE="${PROFILE:-generic}"
TARGET_PATH="armsr/armv8"
ARCH_NAME="armsr-armv8"

# ---------------------------------------------------------------- 1. 版本
if [ -z "${OWRT_VER:-}" ]; then
  log "探测 OpenWrt ${OWRT_SERIES}.x 最新版本 ..."
  OWRT_VER="$(curl -fsSL https://downloads.openwrt.org/releases/ \
    | grep -oE "${OWRT_SERIES//./\\.}\.[0-9]+" | sort -uV | tail -1 || true)"
  [ -n "$OWRT_VER" ] || die "探测失败，请手动指定：OWRT_VER=24.10.2 $0"
fi
log "OpenWrt 版本：$OWRT_VER"

# ---------------------------------------------------------------- 2. ImageBuilder
IB_BASE="openwrt-imagebuilder-${OWRT_VER}-${ARCH_NAME}.Linux-x86_64"
IB_DIR="$DL_DIR/$IB_BASE"

if [ ! -d "$IB_DIR" ]; then
  EXT=""
  for e in tar.zst tar.xz; do
    if curl -fsI "https://downloads.openwrt.org/releases/${OWRT_VER}/targets/${TARGET_PATH}/${IB_BASE}.${e}" >/dev/null 2>&1; then
      EXT="$e"; break
    fi
  done
  [ -n "$EXT" ] || die "找不到 ImageBuilder（版本 $OWRT_VER / ${ARCH_NAME}），检查版本号是否存在"

  log "下载 ImageBuilder (.${EXT}) ..."
  curl -fL --retry 3 -o "$DL_DIR/${IB_BASE}.${EXT}" \
    "https://downloads.openwrt.org/releases/${OWRT_VER}/targets/${TARGET_PATH}/${IB_BASE}.${EXT}"

  case "$EXT" in
    tar.zst) need zstd ;;
  esac
  log "解压 ..."
  tar -xf "$DL_DIR/${IB_BASE}.${EXT}" -C "$DL_DIR"
  [ -d "$IB_DIR" ] || die "解压后目录不存在：$IB_DIR"
fi

# ---------------------------------------------------------------- 3. 包清单
# 说明：这里刻意剔除了所有 kmod-*。厂商内核 5.10 装不了 OpenWrt 打包的 kmod
#      （vermagic / Module.symvers 不匹配），装了也是废文件。
DEFAULT_PKGS="luci-ssl dropbear dnsmasq wpad-basic-mbedtls iw ip-full hostapd-utils"
DEFAULT_EXCL="-firewall4 -nftables -kmod-nft-offload -ppp -ppp-mod-pppoe -odhcp6c -odhcpd-ipv6only -kmod-usb-net-rtl8152 -kmod-usb-net-cdc-ether -kmod-ipt-core"
PKGS="${PKGS:-$DEFAULT_PKGS $DEFAULT_EXCL}"
log "包清单：$PKGS"

# ---------------------------------------------------------------- 4. 注入文件权限
if [ -d "$FILES_DIR" ]; then
  find "$FILES_DIR" -type f \( -path '*/init.d/*' -o -path '*/uci-defaults/*' -o -name '*.sh' \) \
    -exec chmod +x {} + 2>/dev/null || true
fi

# ---------------------------------------------------------------- 5. 构建
log "开始构建（首次约 3-8 分钟）..."
make -C "$IB_DIR" image \
  PROFILE="$PROFILE" \
  PACKAGES="$PKGS" \
  FILES="$FILES_DIR" \
  2>&1 | tee "$LOG_DIR/build-rootfs.log" | tail -25

IMG_GZ="$(ls -t "$IB_DIR"/bin/targets/${TARGET_PATH}/*generic*ext4*.img.gz 2>/dev/null | head -1 || true)"
[ -n "$IMG_GZ" ] || IMG_GZ="$(ls -t "$IB_DIR"/bin/targets/${TARGET_PATH}/*.img.gz 2>/dev/null | head -1 || true)"
[ -n "$IMG_GZ" ] || die "构建没产出 .img.gz，看 $LOG_DIR/build-rootfs.log"
log "产物：$IMG_GZ"

# ---------------------------------------------------------------- 6. 导出 rootfs 目录
rm -rf "$OUT_DIR/rootfs"
mkdir -p "$OUT_DIR/rootfs"
OUT_IMG="$OUT_DIR/openwrt-ext4.img"
gunzip -c "$IMG_GZ" > "$OUT_IMG"

LOOP=""
MNT=""
cleanup() {
  [ -n "$MNT" ]  && sudo_run umount "$MNT" 2>/dev/null || true
  [ -n "$LOOP" ] && sudo_run losetup -d "$LOOP" 2>/dev/null || true
}
trap cleanup EXIT

LOOP="$(sudo_run losetup -fP --show "$OUT_IMG")"
sleep 1
PART="$(largest_partition "$LOOP")"
if [ -n "$PART" ]; then
  SRC_DEV="/dev/$PART"
else
  SRC_DEV="$LOOP"
fi

MNT="$(mktemp -d)"
log "挂载 $SRC_DEV ..."
sudo_run mount -o ro "$SRC_DEV" "$MNT" || die "挂载失败，镜像可能不是 ext4"
sudo_run rsync -aHAX --numeric-ids "$MNT"/ "$OUT_DIR/rootfs"/
cleanup
trap - EXIT
LOOP=""; MNT=""

log "rootfs 导出完成：$OUT_DIR/rootfs（$(du -sh "$OUT_DIR/rootfs" | cut -f1)）"
log "下一步：20-collect-board-info.sh 在板子上跑一次，然后 30-make-sd-image.sh"
