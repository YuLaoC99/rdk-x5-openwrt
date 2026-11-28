<!-- 本文件内容可直接作为 GitHub Release 正文粘贴；标题建议 v10-r8-stable -->

# v10-r8 — RDK X5 OpenWrt 路由器固件（稳定版）

把 RDK X5 变成一台能当主路由用的机器：WiFi 双并发（STA 上游 + AP 下游）、三口同桥、动态 NAT、iptables 防火墙、中文 LuCI。本版是**无 Docker 的验证稳定版**，四轮烧卡实测 + 20 页 LuCI 逐页验收通过。

## 资产

| 文件 | 大小 | 说明 |
|---|---|---|
| `rdk-x5-openwrt-v10-router-20261128.img.xz` | 391 MB (390.4 MiB) | 整卡镜像，Etcher / Rufus / `xzcat \| dd` 直接写 |
| `checksums.txt` | — | 压缩包与解压后镜像的 SHA256 |

```text
XZ  SHA256  20981b87ab79ecbec61eb617fa2fa392bf67023c1ab9912f50b9608b7084fc6c
IMG SHA256  fb43d52b7086964eed3b5c8f9368d6c7383dcfe98436f7c476cc3066bf8f356c
IMG 大小    1,346,371,584 字节 (1.25 GiB)
```

校验：

```sh
sha256sum -c checksums.txt
# Windows: Get-FileHash .\rdk-x5-openwrt-v10-router-20261128.img.xz -Algorithm SHA256
```

## 本版内容

**系统**

- OpenWrt 24.10.2 (r28739) 用户态 + 厂商 6.1.83 内核（`bcm27xx/bcm2711` rootfs，aarch64）
- rootfs 缩到 1 GiB（已用 235 MiB，余 631 MiB），整卡镜像 1.25 GiB
- 中文 LuCI（zh-cn 语言包烤入），概览端口状态补丁显示 `eth0/eth1/wan0/wlan0` 四张卡
- 软件包可在线更新（uhttpd CGI 超时 60s → 300s）

**网络**

- AP + STA 并发默认开启：`wan0` 连上游 5GHz，`wlan0` 发 `RDK-X5-AP`（验证时 STA 149/80MHz + AP 36/20MHz 双信道共存；现 AP 信道 `auto` 跟随 STA）
- 无线全部由打过补丁的 netifd 接管，LuCI 无线页可改可关（AP 卡、客户端卡都在）
- `eth0` + USB 网卡 + `wlan0` 同桥 `br-lan`，USB 网卡热插拔自动入桥
- `rdk-nat` 按默认路由动态识别出口做 MASQUERADE，换上游不用改脚本
- `rdk-firewall`（iptables-legacy）：WAN 入站仅放 DHCP/ICMP，FORWARD 默认 DROP
- 无线省电全关：板直连上游 ping 均值 43.5 → 7.6 ms，最大 234 → 13.3 ms；NAT 转发开销 ≈1 ms
- USB 网卡驱动全量加载：`usbnet / cdc_ether / cdc_ncm / rndis_host / ax88179_178a / r8152 / dm9601 / asix / smsc95xx / lan78xx`

**启动与救援**

- `rdk-crc`(S08) → `rdk-modules`(S09) → `rdk-firewall`(S60) → `rdk-lan`(S98) → `rdk-nat`(S99) 依赖链固化
- `rdk-sta` / `wifi-rdk` 退役为救援脚本，不自启；换 WiFi 用 `wifi-connect "SSID" "密码"`
- 首次启动由 `uci-defaults/99-rdk-x5` 写 root 密码、中文、DHCP、DNS、转发

## 与上一版（v9）的差异

| 项 | v9 | v10-r8（本版） |
|---|---|---|
| AP + STA 并发 | 不支持 | 默认同时开 |
| 防火墙 | 无 | iptables-legacy 基础策略 |
| USB 网卡 | 仅枚举 | 驱动全量加载，即插即用 |
| LuCI 无线页 | 无 AP 入口 | AP 由 uci/netifd 接管，可编辑 |
| 概览端口状态 | 仅以太网口 | 含 `wan0` / `wlan0` |
| CPU 调频 | — | 保持默认 `schedutil`（锁 performance 无收益且发热） |

## 已知问题

| 问题 | 说明 |
|---|---|
| **不能用 `reboot`** | 软件重启会掉进 xmodem 恢复模式。断电 3 秒再上电 |
| `fw4` / `nft` / SQM / offload 不可用 | 厂商内核缺 `NF_TABLES_INET` / `NFT_SET_*`；LuCI 防火墙**配置页改了不生效**，真实规则在 `rdk-firewall` / `rdk-nat` |
| `eth0` 显示 100M | 厂商驱动读 PHY 误报，实际千兆（实测 165 Mbps） |
| 无线页「已连接站点」为空 | AIC 驱动 STA 模式无 `dump_station`，用 `iw dev wan0 link`；AP 模式正常 |
| 不含 Docker | r9 的 Docker 集成实验因 `dockerd` 启动参数缺陷未验收，本版回退到无 Docker |
| 上游 WiFi SSID 是占位符 `xxx` | 首次使用必须自己改，否则无外网 |
| 出厂密码 `88888888` | 首次登录请立即 `passwd` 修改 |

## 刷写提示

1. 用 **5V/5A** 电源，电脑 USB 口供电会反复重启
2. Etcher 直接选 `.img.xz`；Rufus 请先解压出 `.img`
3. 写完整卡，不要手动分区、不要格式化
4. 插卡上电 → `http://192.168.10.1`（root / 88888888）
5. LuCI「网络 → 无线 → wan_sta」填自家 SSID / 密码，或 `wifi-connect "SSID" "密码"`

详细步骤与救砖：[刷写指南](https://github.com/YuLaoC99/rdk-x5-openwrt/blob/main/docs/FLASHING.md)；常见问题：[FAQ](https://github.com/YuLaoC99/rdk-x5-openwrt/blob/main/docs/FAQ.md)。

## 完整变更历史

| 版本 | 内容 |
|---|---|
| v6 | 厂商 9.7GB 镜像缩容到 1.25GB |
| v7 | 冷启动三坑修复（`libcrc32c` 缺失、`config device` 段、AP 抢占 wlan0） |
| v8 | LuCI 中文语言包 |
| v9 | netifd 无线接管（STA 进 `wan0`，LuCI 可见） |
| v10 r1–r6 | AP+STA 并发、防火墙、USB 驱动、AP 迁 uci、端口桥接、延迟调优、概览补丁 |
| v10 r7 | 软件包页更新失败修复（CGI 超时） |
| **v10 r8** | **回退 CPU 锁频，本发布版** |
| v10 r9 | Docker 集成（实验，未发布） |

## 致谢

OpenWrt / LuCI（GPL-2.0）、D-Robotics RDK X5 SDK（内核与 AIC8800 驱动）、netifd 上游社区。

---

**免责声明**：非官方固件，与 D-Robotics 及 OpenWrt 项目无隶属关系。仅供个人学习与家庭网络使用，刷机风险自负。
