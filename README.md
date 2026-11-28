# RDK X5 OpenWrt 路由器固件

把 **地平线 RDK X5** 开发板变成一台开箱即用的 OpenWrt 主路由：WiFi 双并发（STA 连上游 + AP 发下游）、千兆有线 LAN、NAT/DHCP、中文 LuCI，镜像 **1.25 GiB**。

> OpenWrt 24.10.2 (r28739) 用户态 + 地平线厂商 6.1.83 内核合成，四轮烧卡实测迭代，20 页 LuCI 逐页验收。

[English](README.en.md) · 简体中文

|      |                                        |
| ---- | -------------------------------------- |
| 固件版本 | **v10-r8**（稳定版，无 Docker）               |
| 镜像大小 | 1.25 GiB（xz 压缩后 391 MB）                |
| 适用硬件 | RDK X5（Sunrise 5，8×Cortex-A55，aarch64） |
| 基础系统 | OpenWrt 24.10.2 r28739 / 内核 6.1.83     |
| 许可   | GPL-2.0（OpenWrt/LuCI 部分）               |

---

## 这是什么

市面上没有 RDK X5 能直接用的 OpenWrt 镜像——官方只有 Ubuntu 桌面版，而 OpenWrt 官方也不支持这颗 SoC。这个项目做的是**合成**：

- 用户态整套换成 OpenWrt 24.10.2 的 aarch64 rootfs（与树莓派 4 同 ABI）
- 保留厂商内核、内核模块、WiFi 固件（AIC8800D80 只有厂商驱动）
- 打补丁的静态 `netifd` 接管网络与无线，全部配置可以在 LuCI 里改
- 补齐厂商内核缺失的模块依赖链（`libcrc32c` → `nf_conntrack` → `nf_nat` → `iptables`），用 `iptables-legacy` 实现 NAT 与基础防火墙

结果是一台「能当主路由用」的板子，而不是一个能 ping 通的实验品。

## 下载

到 [Releases](https://github.com/YuLaoC99/rdk-x5-openwrt/releases/latest) 下载：

| 资产                                          | 说明                |
| ------------------------------------------- | ----------------- |
| `rdk-x5-openwrt-v10-router-20261128.img.xz` | 完整镜像（含引导分区，整卡写入）  |
| `checksums.txt`                             | SHA256（镜像与压缩包各一份） |

> 压缩包 391 MB，超过 GitHub 单文件 100MB 限制，**只能作为 Release 附件**，不要直接 commit 进仓库。

## ⚠️ 三条铁律（不遵守会以为固件坏了）

1. **不要用 `reboot`。** 本平台软件重启会掉进 xmodem 恢复模式，再也回不到系统。  
   要重启就**断电 3 秒再上电**（不是重启，是拔电源）。
2. **不要动 `/boot`。** 内核、DTB、`boot.scr` 都在里面，改错就起不来。
3. **首次登录立刻改密码。** 出厂 `root / 88888888`，且 SSH 默认开放，接上网络就等于公开。

## 快速开始

**你需要**：RDK X5 板子、**5V/5A** Type-C 电源（用电脑 USB 口供电会反复重启）、≥16GB 正规品牌 microSD、读卡器、网线；调试建议备一根 Micro-USB 数据线（板载串口，115200 8N1）。

```text
1. 校验      sha256sum -c checksums.txt        # Windows: certutil -hashfile <文件> SHA256
2. 写卡      balenaEtcher 直接选 .img.xz；Rufus 先解压成 .img 再写
3. 上电      插卡 → 接电源，等 30 秒左右
4. 进后台    http://192.168.10.1   root / 88888888
5. 配上游    LuCI「网络 → 无线 → wan_sta」填你家 SSID / 密码 → 保存并应用
             或 SSH: wifi-connect "你家SSID" "密码"
```

第 5 步之前，板子的 LAN（192.168.10.1）是通的，但**没有外网**——因为出厂 STA 配置里 SSID 是占位符 `xxx`。

有线接法：板载网口是 **LAN**，不能当 WAN——上级路由的网线插上来，只是把板子接进了那个局域网。**开箱可用的上游只有 WiFi STA 一条路**；USB 千兆网卡默认也桥进 LAN，想拿它当 WAN 得自己改配置（见 [FAQ](docs/FAQ.md)）。

详细图文步骤、常见故障、救砖方法见 **[docs/FLASHING.md](docs/FLASHING.md)**。

## 硬件

| 项    | 型号 / 参数                                              |
| ---- | ---------------------------------------------------- |
| SoC  | D-Robotics Sunrise 5，8× Cortex-A55 @1.5GHz，aarch64   |
| 内存   | 6.91 GiB                                             |
| 板载网口 | hobot_gmac（RTL8211F PHY）× 1，千兆                       |
| WiFi | AIC8800D80（SDIO，5GHz 802.11ac，支持 AP + STA 双 vif 并发）  |
| USB  | 4 口（经 hub），AX88179 / RTL8153 / ASIX / DM9601 等驱动全量内置 |
| 存储   | microSD 启动（板载 NAND 仅放 miniboot）                      |
| 调试   | Micro-USB 串口，115200 8N1（CH340）                       |

## 功能

- **WiFi 双并发**：`wan0` 连上游 5GHz，`wlan0` 发 `RDK-X5-AP`，同射频 AP+STA 并发（AP 信道 `auto`，跟随 STA），都由 netifd 接管，LuCI 可改可关
- **三口同桥**：板载 `eth0` + USB `eth1` + `wlan0` 全部桥进 `br-lan`，USB 网卡热插拔自动入桥
- **NAT**：`rdk-nat` 按默认路由动态识别出口做 MASQUERADE，换上游不用改脚本
- **防火墙**：`iptables-legacy`。WAN 入站只放 DHCP/ICMP，其余 DROP；FORWARD 默认 DROP，由 NAT 规则显式放行
- **中文 LuCI**：zh-cn 语言包烤入，概览端口状态把无线口也显示出来（上游视图补丁）
- **延迟调优**：无线省电全关；NAT 转发开销实测 ≈1ms；板直连上游 ping 从 43.5ms 降到 7.6ms（均值）
- **软件包可在线装**：`opkg update && opkg install <包名>`，CGI 超时已放宽到 300s
- **不做的事**：不含 Docker（见 [版本说明](RELEASE_NOTES.md)）、无硬件 NAT 加速、无 DSA/交换芯片

## 默认参数

| 项        | 值                                       |
| -------- | --------------------------------------- |
| 管理地址     | `http://192.168.10.1`                   |
| 登录       | `root` / `88888888`                     |
| 下游 AP    | `RDK-X5-AP` / `88888888`（5GHz，信道跟随 STA） |
| 上游 WiFi  | 占位符 `xxx`，**必须自己改**                     |
| LAN DHCP | `192.168.10.100–249`，租期 12h             |
| 主机名      | `rdk-x5`，时区 `Asia/Shanghai`             |
| 上游 DNS   | `223.5.5.5` / `119.29.29.29`            |

## 已知限制

| 现象                                  | 原因                                                        | 影响                                   |
| ----------------------------------- | --------------------------------------------------------- | ------------------------------------ |
| `firewall4` / `nft` / SQM / 流量卸载不可用 | 厂商内核缺 `NF_TABLES_INET` 与 `NFT_SET_*`，fw4 建不出 `table inet` | 用 iptables 规则替代；LuCI 防火墙**配置页改了不生效** |
| 「状态 → 防火墙」黄条提示旧版规则                  | 该页是 fw4 视图，检测到 iptables 就提示混用                             | 本机 nftables 规则为 0，直接关掉黄条             |
| 不支持 `reboot`                        | miniboot 无法重新初始化 SD                                       | 断电重上电                                |

## 性能实测（板端）

| 项目            | 数据                                  |
| ------------- | ----------------------------------- |
| 冷启动到可用        | 10 秒级                               |
| NAT 转发额外开销    | ≈1ms                                |
| 有线下载（经 NAT）   | 165 Mbps（受上游 WiFi 空口限制）             |
| 无线省电关闭前后 ping | avg 43.5 → 7.6 ms，max 234 → 13.3 ms |
| rootfs 占用     | 235 MiB / 933 MiB（余 631 MiB）        |

## 从源码构建

需要一台 Linux（root、可 `mount -o loop`）、厂商 RDK X5 镜像、OpenWrt 树莓派 4 ext4 镜像：

```sh
sudo env VENDOR_IMG=/path/to/vendor.img bash tools/make-image.sh   # 合成
sudo bash tools/shrink-image.sh out/xxx.img 1024                   # 缩容到 1GiB rootfs
bash tools/package-img.sh out/xxx.img r8                           # xz 压缩 + 校验 + 回环验证
```

构建细节、netifd 补丁的编译参数、踩坑记录见 **[docs/BUILD.md](docs/BUILD.md)**。

## 仓库结构

```text
├── README.md / README.en.md
├── RELEASE_NOTES.md          # 版本说明（Release 正文）
├── checksums.txt             # 发布资产 SHA256
├── LICENSE                   # GPL-2.0
├── docs/
│   ├── FLASHING.md           # 刷写、首次配置、救砖
│   ├── FAQ.md                # 常见问题
│   ├── BUILD.md              # 从源码构建（脱敏）
│   └── PUBLISH.md            # 发布到 GitHub 的步骤
├── files/                    # 注入镜像的配置与脚本（网络/防火墙/无线/init.d）
├── rootfs-extra/             # 直接覆盖进 rootfs 的文件（netifd 补丁版、汉化包）
└── tools/                    # 构建与打包流水线
```

## 许可与致谢

- OpenWrt / LuCI：GPL-2.0
- D-Robotics RDK X5 SDK：厂商内核、AIC8800 驱动与固件，版权归 D-Robotics
- netifd 补丁基于 OpenWrt 24.10（`7901e66`）

**免责声明**：本项目为非官方固件，与地平线（D-Robotics）及 OpenWrt 项目无隶属关系。刷机有风险，仅供个人学习与家庭网络使用，造成的设备损坏、数据丢失或网络问题由使用者自行承担。请勿用于商业分发或对外提供服务。
