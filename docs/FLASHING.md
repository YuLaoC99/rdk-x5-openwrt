# 刷写与首次配置

> 面向第一次给 RDK X5 刷 OpenWrt 的人。全程只动 microSD，**不碰板载 NAND**，所以刷坏了大不了重写卡。

## 0. 准备清单

| 物品 | 规格 | 说明 |
|---|---|---|
| 电源 | Type-C，**5V/5A** | 唯一推荐规格。用电脑 USB 口供电会反复重启，九成「刷完起不来」都是它 |
| microSD | ≥16GB，U3/A1，正规品牌 | 杂牌卡会出现「写入成功但起不来」；本项目还遇到过 32GB 劣质卡 mkfs 时整卡 I/O 故障 |
| 读卡器 | USB 3.0 更好 | 写整卡镜像 |
| Micro-USB 数据线 | **数据线**，不是纯充电线 | 板载 UART（CH340），唯一可靠的调试通道 |
| 网线 | 千兆 | 接 PC 或下游设备 |
| 软件 | balenaEtcher（推荐）/ Rufus / 7-Zip | Etcher 直接支持 `.img.xz` |

## 1. 下载与校验

从 [Releases](https://github.com/YuLaoC99/rdk-x5-openwrt/releases/latest) 下载 `.img.xz` 和 `checksums.txt`，先校验再写卡。

**Windows（PowerShell）**

```powershell
Get-FileHash .\rdk-x5-openwrt-v10-router-20261128.img.xz -Algorithm SHA256
# 或
certutil -hashfile .\rdk-x5-openwrt-v10-router-20261128.img.xz SHA256
```

**Linux**

```sh
sha256sum -c checksums.txt
```

**macOS**

```sh
shasum -a 256 rdk-x5-openwrt-v10-router-20261128.img.xz
```

哈希与 `checksums.txt` 里 `XZ_SHA256` 一致才继续。

## 2. 写卡

### Windows — balenaEtcher（推荐）

1. Etcher → **Flash from file** → 选 `.img.xz`（不用手动解压）
2. **Select target** → 选你的 SD 卡（**别选成移动硬盘**）
3. **Flash!** → 完成后如果 Windows 弹「需要格式化」，点**取消**

### Windows — Rufus

Rufus 对 `.xz` 支持不稳定，**先用 7-Zip 解压出 `.img`**，再：

1. 设备选 SD 卡 → 选择 `.img` → 开始
2. 写入模式选「DD 镜像模式」（Rufus 通常会自动提示）

### Linux — 命令行

```sh
lsblk                                   # 确认目标盘，例：/dev/sdb（千万别选错）
xzcat rdk-x5-openwrt-v10-router-20261128.img.xz | sudo dd of=/dev/sdb bs=4M status=progress conv=fsync
sync
```

### macOS — 命令行

```sh
diskutil list                           # 确认目标盘，例：disk4
brew install xz                          # 若没有 xz
xz -dc rdk-x5-openwrt-v10-router-20261128.img.xz | sudo dd of=/dev/rdisk4 bs=4m
sync
```

写入完成后**不要格式化、不要调整分区**。整卡布局是：

| 分区 | 起始 | 大小 | 内容 |
|---|---|---|---|
| p1 | 4 MiB | 256 MiB FAT32 | 厂商引导辅助（`hobot_config.sh`） |
| p2 | 260 MiB | 1 GiB ext4 | 根文件系统 + `/boot`（内核、DTB、`boot.scr`） |

## 3. 上电与首次进入

1. 插卡 → 接 5V/5A 电源
2. 等 20–30 秒（冷启动到可用是 10 秒级，首次启动会多做一次 uci-defaults 初始化）
3. PC 用网线接板载网口，PC 会自动拿到 `192.168.10.100–249` 的地址
4. 浏览器打开 `http://192.168.10.1`，登录 `root / 88888888`

> PC 拿不到地址？把 PC 网卡临时设成静态 `192.168.10.2/24` 再试。

**串口（可选但强烈建议备着）**：Micro-USB 接板子 UART，115200 8N1，无流控。上电能看到 U-Boot 和 procd 日志，出问题第一时间有输出可看。

## 4. 首次配置（按顺序做）

### 4.1 改密码（必做）

```sh
passwd                                   # 改 root 密码
```

LuCI：系统 → 管理权 → 修改密码。

### 4.2 连上游 WiFi（必做，否则没有外网）

出厂 STA 的 SSID 是占位符 `xxx`，必须改成你家的。

**方式 A — LuCI**：网络 → 无线 → 点 `wan_sta`（Client 模式）→ 修改 → 填 SSID / 密码 → 保存并应用。

**方式 B — 命令行**：

```sh
wifi-connect "你家SSID" "密码"            # 约 15 秒断网后恢复
```

**验证**：

```sh
iw dev wan0 link | head -4               # 应显示 SSID / 信号 / 速率
ifstatus wan | head -6                   # up: true
ping -c 3 223.5.5.5                      # 通即成功
```

> 只支持 5GHz。2.4GHz 上游需要另配（AIC8800D80 的 2.4G 未在本项目验证）。

### 4.3 改下游 AP（建议）

LuCI：网络 → 无线 → `ap`（Master 模式）→ 改 SSID / 密码。默认 `RDK-X5-AP / 88888888`。

### 4.4 改 LAN 网段（按需）

如果上游路由也是 `192.168.10.x`，会冲突：

```sh
uci set network.lan.ipaddr='192.168.8.1'
uci commit network
/etc/init.d/network restart               # 打补丁的 netifd 支持反复 restart
```

之后用新地址访问，PC 重新拿 DHCP。

### 4.5 换 DNS（按需）

```sh
uci add_list dhcp.@dnsmasq[0].server='8.8.8.8'
uci commit dhcp
/etc/init.d/dnsmasq restart
```

## 5. 验收清单

```sh
ip -4 a | grep inet                      # br-lan 192.168.10.1 + wan0 上游地址
brctl show                               # eth0 / eth1 / wlan0 都在 br-lan
iptables -t nat -L POSTROUTING -n -v     # MASQUERADE 计数在涨
ping -c 3 223.5.5.5                      # 板子自身出网
```

PC 侧：`ping 223.5.5.5`、打开网页。手机连 `RDK-X5-AP` 应能拿到 `192.168.10.x` 并上网。

## 6. 故障排查

| 现象 | 可能原因 | 处理 |
|---|---|---|
| 上电无任何串口输出 | 供电不足 / 卡没插好 / 卡写坏 | 换 5V/5A 电源，重写卡 |
| 串口停在 `Waiting for root device` | 分区表被改动 | 重写整卡镜像，不要手动分区 |
| `Kernel panic: No working init found` | 写入了错误架构的 rootfs | 用本仓库的镜像，别混用 armhf |
| 能进 LuCI，但 PC 拿不到 IP | 网线接错口 / PC 网卡是静态旧地址 | 换口，PC 改自动获取 |
| 有 LAN 无外网 | STA 未连上（SSID 还是 `xxx` / 密码错 / 上游是 2.4G） | `iw dev wan0 link` 看状态，重跑 `wifi-connect` |
| 手机连 AP 卡在「获取 IP」 | `wlan0` 没桥进 `br-lan` | `brctl show`；`/etc/init.d/rdk-lan restart` |
| LuCI 打不开但能 ping 通 | uhttpd 没起 | 串口 `/etc/init.d/uhttpd restart`，看 `logread` |
| 软重启后彻底失联 | 掉进 xmodem 恢复模式 | **断电 3 秒再上电**，不要按复位键长按 |
| 忘记密码 | — | 串口进不去就重刷；能进串口可改 `/etc/shadow` |

## 7. 救砖（XBurn）

适用：卡里系统起不来、U-Boot 也进不去、或动过 NAND。

| 步骤 | 内容 |
|---|---|
| 1 | 下载 miniboot 包：`https://archive.d-robotics.cc/downloads/miniboot/rdk_x5/` |
| 2 | 接线：Micro-USB 串口 + Type-C 烧录口 + 独立 5V/5A 供电 |
| 3 | XBurn 参数：产品 `RDK X5`、介质 `NAND`、固件类型 `secure`、连接 `Serial+USB`、模式 `xmodem_fastboot`、波特率 `115200` |
| 4 | 开始升级，按提示插拔电源 |

判据：**板子完全起不来** → `Serial+USB`；**还能进 U-Boot** → 纯 `USB`，先在 U-Boot 里执行 `fastboot 0`。

## 8. 回滚到官方系统

1. 拔卡，插读卡器
2. 用 Etcher 写回 D-Robotics 官方 Ubuntu 镜像（`.img.xz` 同样直接选）
3. 插卡上电

全程没动 NAND，所以随时可回。**在 OpenWrt 能稳定启动三次之前，不要尝试写 eMMC/NAND。**
