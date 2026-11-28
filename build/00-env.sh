#!/usr/bin/env bash
# 公共环境与工具函数。所有 build/*.sh 都 source 本文件。
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$PROJECT_ROOT/build"
FILES_DIR="$PROJECT_ROOT/files"
DL_DIR="${DL_DIR:-$PROJECT_ROOT/.cache}"
OUT_DIR="${OUT_DIR:-$PROJECT_ROOT/out}"
LOG_DIR="$PROJECT_ROOT/logs"
mkdir -p "$DL_DIR" "$OUT_DIR" "$LOG_DIR"

log()  { printf '\033[36m[%s]\033[0m %s\n' "$(date +%H:%M:%S)" "$*"; }
warn() { printf '\033[33m[WARN]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[31m[FAIL]\033[0m %s\n' "$*" >&2; exit 1; }

need() {
  local c
  for c in "$@"; do
    command -v "$c" >/dev/null 2>&1 || die "缺少命令：$c（apt install 一下）"
  done
}

require_linux() {
  [ "$(uname -s)" = "Linux" ] || die "本脚本必须在 Linux / WSL2 里跑（当前：$(uname -s)）"
}

require_root_or_sudo() {
  if [ "$(id -u)" -ne 0 ]; then
    command -v sudo >/dev/null 2>&1 || die "需要 root 或 sudo"
    sudo -n true 2>/dev/null || warn "sudo 需要密码，中途可能会提示输入"
  fi
}

sudo_run() {
  if [ "$(id -u)" -eq 0 ]; then "$@"; else sudo "$@"; fi
}

# 找块设备上最大的分区（用于 OpenWrt 镜像 / SD 卡）
largest_partition() {
  local dev="$1"
  lsblk -lnb -o NAME,SIZE,TYPE "$dev" 2>/dev/null \
    | awk '$3=="part"{print $2, $1}' \
    | sort -nr | head -1 | awk '{print $2}'
}
