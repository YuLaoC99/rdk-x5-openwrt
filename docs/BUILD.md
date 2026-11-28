# 从源码构建

> 构建需要 **Linux + root**（能 `mount -o loop`）。Windows 上可用 WSL2、VMware 或任意 x86 Linux 主机。整套流程只依赖 `util-linux` / `coreutils` / `xz`，不需要 Docker。

## 原理

RDK X5 没有 OpenWrt 官方支持。本项目做的是「换用户态、留内核」：

1. 以 D-Robotics 官方 Ubuntu 镜像为底板（分区表、`/boot`、厂商内核与模块、WiFi 固件都在）
2. 把 p2 清空，铺上 OpenWrt 24.10.2 树莓派 4 的 aarch64 rootfs（同 ABI）
3. 把厂商的 `/boot`、`/lib/modules`、`/lib/firmware` 原样放回
4. 注入 `files/`（网络/防火墙/无线/init 脚本）与 `rootfs-extra/`（补丁版 netifd、汉化包）
5. 缩容 rootfs 到 1 GiB，修正 MBR，校验

## 需要准备的文件

| 文件 | 来源 | 用途 |
|---|---|---|
| 厂商镜像 `rdk-x5-ubuntu22-preinstalled-desktop-*.img` | [D-Robotics 下载站](https://archive.d-robotics.cc/) | 提供分区表 / 内核 / 模块 / WiFi 固件 |
| OpenWrt 24.10.2 `bcm27xx/bcm2711` ext4 factory 镜像 | [OpenWrt 下载站](https://downloads.openwrt.org/releases/24.10.2/targets/bcm27xx/bcm2711/) | 提供用户态 |
| 18.06 时代的 netifd 源码 + SDK（仅当你要重编 netifd） | OpenWrt SDK 24.10.2 | 生成 `rootfs-extra/sbin/netifd` |

仓库里已带 `rootfs-extra/sbin/netifd`（1.96MB，静态链接，含 debug_info），**不重编就不用 SDK**。

## 构建

```sh
git clone https://github.com/<你的用户名>/rdk-x5-openwrt.git
cd rdk-x5-openwrt

# 1) 合成镜像（原位改写 VENDOR_IMG 的 p2）
sudo env VENDOR_IMG=/path/to/vendor.img \
     OPENWRT_IMG=/path/to/openwrt-24.10.2-bcm27xx-bcm2711-rpi-4-ext4-factory.img \
     bash tools/make-image.sh

# 2) 若底板是 9.7GB 官方镜像，缩容到 1GiB rootfs
sudo bash tools/shrink-image.sh out/rdk-x5-openwrt-v0.img 1024

# 3) 压缩 + 校验 + 回环验证
bash tools/package-img.sh out/rdk-x5-openwrt-v0.img r8
```

`make-image.sh` 的 8 个步骤：

| 步 | 动作 | 失败后果 |
|---|---|---|
| 1 | 按 MBR 算出 Linux 分区偏移，`mount -o loop,offset=` 挂载 | — |
| 2 | 把 `/boot`、`/lib/modules`、`/lib/firmware` 移出保管 | 丢内核/驱动 → 起不来 |
| 3 | 清空 p2 | — |
| 4–5 | 挂 OpenWrt ext4 镜像，`cp -a` 全量铺设 | — |
| 6 | 厂商三件套放回 | WiFi/启动失败 |
| 7 | 注入 `files/`、删除树莓派无线残留 | 网络配置错 |
| 8 | 校验 7 个关键点（`/sbin/init`、内核、`netifd`、`rdk-modules`…） | 缺一个即退出，不产出废镜像 |

## 目录约定

```text
files/          # 原样注入 rootfs 的配置（/etc/config、/etc/init.d、/usr/bin）
rootfs-extra/   # 直接覆盖的文件（netifd、lmo 语言包、xtables-legacy-multi）
tools/          # make-image / shrink / package / 串口工具
out/            # 产物（不入库）
```

`files/` 里的脚本会被 `make-image.sh` 建好 `S08`–`S99` 启动链接，**改完必须重跑构建**，板上直接改只对当前卡有效。

## netifd 补丁（可选重编）

厂商内核的 netlink 对 `IFLA_BR_STP_STATE` / `IFLA_BR_MCAST_*` 整组属性返回 `-10`，netifd 建桥失败；且 `system_if_clear_state()` 会先把已存在的 `br-lan` 删掉。补丁两处，缺一不可：

| 文件 | 改动 |
|---|---|
| `system-linux.c` `system_bridge_addbr()` | netlink 失败后回退 `/sbin/ip link add name %s type bridge`，8×200ms 重试 |
| `system-linux.c` `system_if_clear_state()` | 遇到已存在网桥不再删除，直接 return |

编译要点：

- 源码锁 OpenWrt 24.10 提交：netifd `7901e66`、libubox `49056d1`、ubus `60e0404`
- **必须静态链接**：板上库名是 `libubox.so.20240329`，动态二进制找 `libubox.so` 永远失败
- 摘掉 `ucode` / `udebug-ubus`（24.10 ABI 里没有）
- 产物约 1.96MB，`file` 应显示 `statically linked`

完整脚本见 `tools/build-netifd.sh`。

## 常见构建问题

| 报错 | 原因 | 处理 |
|---|---|---|
| `pipefail` / `$'\r': command not found` | Windows 编辑器把脚本写成 CRLF | `sed -i 's/\r$//' tools/*.sh` |
| `e2fsck` 报 `need terminal for interactive repairs` | 非交互 stdin | 用 `e2fsck -fp`（preen 模式） |
| `truncate`/`dd` 报 `EACCES` | `/tmp` 有 `fs.protected_regular=2`，root 改别人属主的文件 | 用属主身份执行，别加 sudo |
| `resize2fs` 块数算错 | 它报的是**文件系统块**（4096B），不是 KiB | 按 `字节数 / 4096` 换算 |
| 挂载报 `overlapping loop device exists` | 上一个 loop 没释放 | `losetup -d` 或 `umount` 后重试 |

## 发布打包

`tools/package-img.sh` 做四件事：`xz -9e -T0` 压缩 → SHA256 → **解压回环校验**（解压后哈希必须等于原镜像）→ 滚动保留最新 3 个版本。产物落在 `out/versions/`。

发布到 GitHub 时：**镜像作为 Release 附件**（>100MB 不能进 git），仓库只放源码、文档与 `checksums.txt`。
