#!/bin/sh
# 交叉编译打过补丁的 netifd（给 RDK X5 用）
#
# 背景：厂商内核的 netlink 不接受 netifd 建桥时发的 IFLA_BR_* 属性组合，
#       system_bridge_addbr() 返回 -10，导致 netifd 每次 reload 都
#       「先删 br-lan，再建不回来」，LuCI 里任何保存动作都会把 LAN 弄断。
#
# 补丁：system_bridge_addbr() 失败时回退到 `/sbin/ip link add ... type bridge`。
#
# 用法：在 x86_64 Ubuntu 上以普通用户跑（需要 sudo 装依赖）
#   sh tools/build-netifd.sh
#
# 前置：
#   - ~/nbsrc 下已克隆 netifd / libubox / ubus / uci / libnl-tiny / json-c
#   - SDK 已解压到 ~/openwrt-sdk-24.10.2-bcm27xx-bcm2711_gcc-13.3.0_musl.Linux-x86_64
#   - 已装：build-essential gawk cmake pkg-config libncurses-dev python3-distutils

set -e

SDK=${SDK:-$HOME/openwrt-sdk-24.10.2-bcm27xx-bcm2711_gcc-13.3.0_musl.Linux-x86_64}
TC=$SDK/staging_dir/toolchain-aarch64_cortex-a72_gcc-13.3.0_musl
PREFIX=${PREFIX:-$HOME/nbroot}
SRC=${SRC:-$HOME/nbsrc}
CC=$TC/bin/aarch64-openwrt-linux-gcc

export PKG_CONFIG_PATH=$PREFIX/lib/pkgconfig
export PKG_CONFIG_LIBDIR=$PREFIX/lib/pkgconfig

mkdir -p "$PREFIX"

build() {
	dir=$1; shift
	cd "$SRC/$dir"
	rm -rf build CMakeCache.txt CMakeFiles
	mkdir build && cd build
	cmake -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_C_COMPILER="$CC" \
	      -DCMAKE_C_FLAGS="-O2 -pipe -mcpu=cortex-a72" \
	      -DCMAKE_INSTALL_PREFIX="$PREFIX" \
	      -DCMAKE_FIND_ROOT_PATH="$TC;$PREFIX" \
	      -DCMAKE_PREFIX_PATH="$PREFIX" \
	      -DCMAKE_BUILD_TYPE=Release "$@" .. > cmake.log 2>&1 \
		|| { echo "!! $dir cmake 失败"; tail -8 cmake.log; exit 1; }
	make -j4 > make.log 2>&1 || { echo "!! $dir 编译失败"; tail -15 make.log; exit 1; }
	make install >> make.log 2>&1 || true
	echo "== $dir ok"
}

echo ">>> json-c"
[ -d "$SRC/json-c" ] || git clone --depth 1 https://github.com/json-c/json-c.git "$SRC/json-c"
build json-c -DBUILD_SHARED_LIBS=ON -DBUILD_TESTING=OFF -DDISABLE_WERROR=ON

echo ">>> libnl-tiny"
build libnl-tiny

echo ">>> libubox（源码内构建，它的 .pc 只认源码目录）"
cd "$SRC/libubox"
rm -rf build CMakeCache.txt CMakeFiles
cmake -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_C_COMPILER="$CC" \
      -DCMAKE_C_FLAGS="-O2 -pipe -mcpu=cortex-a72" \
      -DCMAKE_INSTALL_PREFIX="$PREFIX" \
      -DCMAKE_FIND_ROOT_PATH="$TC;$PREFIX" \
      -DCMAKE_PREFIX_PATH="$PREFIX" -DCMAKE_BUILD_TYPE=Release \
      -DBUILD_LUA=OFF -DBUILD_EXAMPLES=OFF . > /tmp/ubox.log 2>&1
make -j4 >> /tmp/ubox.log 2>&1
make install >> /tmp/ubox.log 2>&1
echo "== libubox ok"

echo ">>> ubus"
build ubus -DBUILD_LUA=OFF -DBUILD_EXAMPLES=OFF

echo ">>> uci"
build uci -DBUILD_LUA=OFF

echo ">>> 头文件补齐（libubox 少装 udebug.h / list.h）"
cp "$SRC"/libubox/*.h "$PREFIX/include/"

echo ">>> netifd 打补丁"
python3 - "$SRC/netifd" <<'PY'
import io, re, sys
d = sys.argv[1]

# 1) 建桥失败时用 ip 命令兜底
p = d + "/system-linux.c"
s = io.open(p, encoding="utf-8").read()
old = """	if (rv)
		D(SYSTEM, "Error adding bridge '%s': %d", bridge->ifname, rv);

	return rv;
}"""
new = """	if (rv) {
		char cmd[192];
		snprintf(cmd, sizeof(cmd),
			"/sbin/ip link add name %s type bridge 2>/dev/null || /sbin/ip link show %s >/dev/null 2>&1",
			bridge->ifname, bridge->ifname);
		if (!system(cmd)) {
			D(SYSTEM, "Bridge '%s' created via ip fallback", bridge->ifname);
			rv = 0;
		} else {
			D(SYSTEM, "Error adding bridge '%s': %d", bridge->ifname, rv);
			rv = -1;
		}
	}

	return rv;
}"""
if "ip fallback" not in s:
    assert old in s, "system_bridge_addbr 结构变了，需要手工核对"
    io.open(p, "w", encoding="utf-8").write(s.replace(old, new, 1))

# 2) 去掉 ucode / udebug-ubus 这两个可选依赖（24.10 的 ABI 里没有）
p = d + "/CMakeLists.txt"
s = io.open(p, encoding="utf-8").read()
for a, b in [(" proto-ucode.c", ""), ("vrf.c ucode.c)", "vrf.c)"),
             (" ${ucode}", ""), (" ${udebug}", ""), (" ${ucode_include_dir}", ""),
             ("FIND_LIBRARY(ucode NAMES ucode)", ""),
             ("FIND_PATH(ucode_include_dir ucode/vm.h)", ""),
             ("FIND_LIBRARY(udebug NAMES udebug)", ""),
             ("-Werror", "-Wno-error")]:
    s = s.replace(a, b)
io.open(p, "w", encoding="utf-8").write(s)

# 3) main.c 里的 ucode 调用与 udebug-ubus ring
p = d + "/main.c"
s = io.open(p, encoding="utf-8").read()
s = s.replace('#include "ucode.h"', "/* ucode disabled */")
s = s.replace("\tnetifd_ucode_init();", "\t/* netifd_ucode_init(); */")
s = s.replace("\tnetifd_ucode_free();", "\t/* netifd_ucode_free(); */")
s = re.sub(r"static struct udebug_ubus_ring rings\[\] = \{.*?\n\};\n", "", s, flags=re.S)
s = re.sub(r"udebug_ubus_apply_config\(&ud, rings, ARRAY_SIZE\(rings\), data, enabled\);",
           "(void)ctx; (void)data; (void)enabled;", s)
s = re.sub(r"\tfor \(size_t i = 0; i < ARRAY_SIZE\(rings\); i\+\+\)\n\t\tudebug_ubus_ring_init\(&ud, &rings\[i\]\);\n", "", s)
io.open(p, "w", encoding="utf-8").write(s)
print("netifd patched")
PY

echo ">>> netifd"
build netifd

echo
echo "产物：$PREFIX/sbin/netifd"
ls -l "$PREFIX/sbin/netifd"
echo
echo "下一步：把 netifd 推到板子上试"
echo "  cp /sbin/netifd /sbin/netifd.bak && cp netifd /sbin/netifd && /etc/init.d/network restart"
echo "  若失败：cp /sbin/netifd.bak /sbin/netifd && /etc/init.d/network restart"
