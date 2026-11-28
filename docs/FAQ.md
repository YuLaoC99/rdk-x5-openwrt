# 常见问题

## 网络

### 为什么没有 WAN 口？光猫网线插哪？

板子只有 **1 个** 板载千兆口（`eth0`），没有交换芯片，也没有 DSA。这个口被固定为 **LAN**，和 USB 网卡、WiFi AP 一起桥进 `br-lan`。

上游只有两条路：

- **WiFi STA**（默认，`wan0` 连你家路由/光猫的 WiFi，5GHz）
- **USB 千兆网卡**（AX88179 等）——但注意：USB 网卡默认也桥进 LAN，**不是 WAN**。想用它做有线 WAN 需要自己改配置（把该口从 `br-lan` 摘出来建 `wan` 接口），本项目未提供开箱配置。

### 上游 WiFi 怎么改？

```sh
wifi-connect "SSID" "密码"
```

或 LuCI：网络 → 无线 → `wan_sta` → 修改。约 15 秒断网后恢复。验证：`iw dev wan0 link`。

### 上游是 2.4GHz 怎么办？

未验证。`/etc/config/wireless` 里 `radio0` 固定 `band '5g'`、`htmode 'HT80'`。要用 2.4G 需自行改 `band '2g'`、`htmode 'HT20'`、`channel 'auto'`，AIC8800D80 的 2.4G 驱动行为本项目没测过。

### 能当旁路由吗？

可以，但不推荐按现在这套配置改：本固件是**主路由**布局（LAN 有 DHCP、WAN 做 NAT）。旁路由需要关 DHCP、只保留一个 LAN 口、网关指向主路由——等于重做网络层，`rdk-nat` / `rdk-firewall` / `rdk-lan` 都要改。

### 支持 IPv6 吗？

**默认关闭**：`99-rdk-x5` 里停用了 `odhcpd`，只做 IPv4 NAT。厂商内核的 IPv6 模块是否齐全未验证，不保证能开。

### 支持 PPPoE 拨号吗？

镜像未内置 `pppd` / `pppoe`，且厂商内核缺 `kmod-pppoe` 的可能性很高（模块全靠手动 `insmod`，没有 `depmod`）。**未验证，不建议指望。**

## 系统

### 为什么不能用 `reboot`？

这是本平台最坑的一条：软件重启会让 SoC 进入 **xmodem 恢复模式**，miniboot 无法重新初始化 SD 卡，板子就停在那儿，看起来像变砖。

**任何重启都断电 3 秒再上电。** 这条同样适用于 LuCI 里的「重启」按钮和 `opkg` 升级后的重启提示。

### `eth0` 显示 100M，是网口坏了吗？

不是。厂商 `hobot_gmac` 驱动读 PHY 状态不准，LuCI/`ethtool` 都报 100M。实际链路是千兆：对端 Realtek 网卡报告协商 1Gbps，经该口实测下载 165 Mbps（已超过百兆物理上限）。

### 防火墙页面提示「检测到旧版规则」，改了也不生效？

厂商内核有 `nf_tables` 基础模块，但缺 `NF_TABLES_INET` / `NFT_SET_*`，`fw4` 的 `table inet` 建不出来。所以：

- 真正的规则在 `/etc/init.d/rdk-firewall`（S60）和 `/etc/init.d/rdk-nat`（S99），用 `iptables-legacy`
- LuCI「网络 → 防火墙」是 fw4 的配置编辑器，**改了不生效**
- 「状态 → 防火墙」的黄条是因为该页检测到 iptables 规则，本机 nftables 规则数为 0，直接关掉黄条
- 想看真实规则：LuCI 该页点「iptables 规则概况」，或 `iptables -L -n -v`

### 无线页「已连接站点」是空的，概况里 BSSID 还是自己？

AIC8800 驱动在 **STA 模式**下没实现 `dump_station`，`iwinfo assoclist` 拿不到列表；`iwinfo info` 的 BSSID/signal 也报不全。**AP 模式是正常的**（手机连上后能看到站点）。

看 STA 状态用：

```sh
iw dev wan0 link
```

### 软件包「更新列表」要转 90 秒，是卡住了吗？

不是。经 WiFi 上游拉 6 个源索引就是这个速度。CGI 超时已从 60s 放宽到 300s，等它跑完即可。

注意：软件包列表存在 `/tmp`（tmpfs），**重启后要重新更新**。

### 能装 Docker 吗？

**这个稳定版不含 Docker**（无 `dockerd`/`docker` 二进制，也无 dockerman 页面）。

历史上有 r9 实验版集成了 Docker 27.3.1，但 `dockerd` 启动参数传递有缺陷（`procd_set_param args` 不是有效键，参数必须并进 `command` 一行），未完成验收，**不建议使用**。要 Docker 请等后续版本或自行按 `docs/BUILD.md` 重建。

### 能装到板载 NAND / eMMC 吗？

不建议。板载 128MB NAND 只放 miniboot，系统设计为 SD 卡启动。写 NAND 是唯一可能真正变砖的操作，且本项目没做过。

### 怎么恢复出厂设置？

没有 reset 按钮方案，直接**重写卡**（见 [FLASHING.md](FLASHING.md)）最干净。只想清配置的话：

```sh
rm -rf /etc/config/*.bak
cp /rom/etc/config/* /etc/config/ 2>/dev/null
# 或逐个 uci 改回，见 README 默认参数表
```

注意 `/etc/config/network` 里**不能加 `config device` 段**，加了 LAN 会挂。

### 怎么扩容 rootfs？卡明明有 64GB。

镜像的 p2 固定 1 GiB（已用 235 MiB，余 631 MiB），**换大卡不会自动扩容**。要扩得在 Linux 上做：

```sh
truncate -s 4G image.img
# 改 MBR p2 扇区数（偏移 474，4 字节小端）
losetup --offset 272629760 --sizelimit <新rootfs字节数> /dev/loop0 image.img
resize2fs /dev/loop0
```

改完记得 `e2fsck -f` 复检。日常 631 MiB 余量装 opkg 包够用，除非你要跑容器。

### 固件怎么升级？

**只能重刷**（这不是 OpenWrt 官方 target，没有 `sysupgrade` 流程）。升级前在 LuCI「系统 → 备份/恢复」导出配置，重刷后导回；跨大版本可能有配置结构变化，建议只挑需要的文件恢复。

## 硬件

### 支持哪些 USB 网卡？

驱动全量内置并开机加载：`usbnet`、`cdc_ether`、`cdc_ncm`、`rndis_host`、`ax88179_178a`、`r8152`/`r8153_ecm`、`dm9601`、`asix`、`smsc95xx`、`lan78xx`。实测 AX88179 即插即用，热插拔自动桥进 `br-lan`。

### 功耗和温度？

无风扇被动散热。锁频满载时实测 61°C；默认 `schedutil` 调频更凉（未单独记录）。长时间高负载建议加散热片，别放在密闭弱电箱里。

### 电源能用 PD 充电头吗？

可以，但必须能稳定输出 **5V/5A**。普通 5V/2A 充电头在 WiFi 满速 + USB 网卡时会掉压重启。

---

没找到答案？开 [Issue](https://github.com/YuLaoC99/rdk-x5-openwrt/issues) 时请附：镜像版本、`logread` 输出、`iw dev` / `ip -4 a` / `brctl show` 结果、串口日志最后 30 行。
