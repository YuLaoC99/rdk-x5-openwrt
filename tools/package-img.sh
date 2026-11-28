#!/usr/bin/env bash
# 版本化打包：镜像 → out/versions/<名>.img.xz + 校验文件，滚动保留最新 3 个版本。
# 不再向 out/release/ 输出（该目录已冻结，仅供历史参照）。
#
# 用法：bash tools/package-img.sh <image.img> <版本标签>
#   例：bash tools/package-img.sh out/rdk-x5-openwrt-v10-router.img r9
set -euo pipefail
cd "$(dirname "$0")/.."

IMG="${1:?用法: package-img.sh <image.img> <版本标签>}"
TAG="${2:?用法: package-img.sh <image.img> <版本标签>}"
KEEP=3

mkdir -p out/versions
NAME="rdk-x5-openwrt-v10-${TAG}"
echo "[1/4] 压缩 $IMG -> out/versions/${NAME}.img.xz"
xz -9e -T0 -k -c "$IMG" > "out/versions/${NAME}.img.xz"

echo "[2/4] 生成校验"
RAW_SHA=$(sha256sum "$IMG" | cut -d' ' -f1)
XZ_SHA=$(sha256sum "out/versions/${NAME}.img.xz" | cut -d' ' -f1)
cat > "out/versions/${NAME}.checksums.txt" <<EOF
# ${NAME} (2026-11-28)
# 解压后镜像 ${NAME}.img:
SHA256: ${RAW_SHA}
# 压缩包 ${NAME}.img.xz:
SHA256: ${XZ_SHA}
EOF
cat "out/versions/${NAME}.checksums.txt"

echo "[3/4] 回环验证（解压后哈希必须与原镜像一致）"
RT=$(xz -T0 -d -c "out/versions/${NAME}.img.xz" | sha256sum | cut -d' ' -f1)
[ "$RT" = "$RAW_SHA" ] || { echo "FAIL: 回环哈希不一致 $RT != $RAW_SHA"; exit 1; }
echo "roundtrip ok: $RT"

echo "[4/4] 滚动保留最新 ${KEEP} 个版本"
ls -1t out/versions/*.img.xz 2>/dev/null | tail -n +$((KEEP + 1)) | while read -r old; do
  base=$(basename "$old" .img.xz)
  rm -f "$old" "out/versions/${base}.checksums.txt"
  echo "pruned: $base"
done
ls -1 out/versions/ | sort
echo "DONE: out/versions/${NAME}.img.xz"
