# OpenWrt Router Firmware for RDK X5

Turn a **D-Robotics RDK X5** (Sunrise 5, 8× Cortex-A55, aarch64) into a working OpenWrt main router: concurrent WiFi STA uplink + AP downlink, gigabit LAN, NAT/DHCP, Chinese LuCI, in a **1.25 GiB** image.

> OpenWrt 24.10.2 (r28739) userland on top of the vendor 6.1.83 kernel. Four flash-and-test cycles, all 20 LuCI pages verified page by page.

[简体中文](README.md) · English

|         |                                                        |
| ------- | ------------------------------------------------------ |
| Version | **v10-r8** (stable, no Docker)                         |
| Image   | 1.25 GiB raw, xz-compressed asset on the Releases page |
| Base    | OpenWrt 24.10.2 r28739 / kernel 6.1.83                 |
| License | GPL-2.0 (OpenWrt/LuCI parts)                           |

---

## Why this exists

There is no OpenWrt image for RDK X5. OpenWrt does not support this SoC, and the vendor only ships Ubuntu. This project **composes** one:

- Replaces the userland with OpenWrt 24.10.2 arm64 rootfs (same ABI as Raspberry Pi 4)
- Keeps the vendor kernel, kernel modules and AIC8800D80 WiFi firmware (no mainline driver exists)
- Ships a patched static `netifd` so bridges and wireless are managed by netifd and editable in LuCI
- Rebuilds the missing module chain (`libcrc32c` → `nf_conntrack` → `nf_nat` → `iptables`) and implements NAT/firewall with `iptables-legacy`

## Download

Grab the `.img.xz` and `checksums.txt` from [Releases](https://github.com/YuLaoC99/rdk-x5-openwrt/releases/latest). Verify SHA256 before flashing.

## ⚠️ Three hard rules

1. **Never `reboot` from software.** On this platform a soft reboot drops the SoC into xmodem recovery and it will not come back. Power-cycle instead: unplug for 3 seconds, plug back in.
2. **Never touch `/boot`.** Kernel, DTB and `boot.scr` live there.
3. **Change the password on first login.** Default is `root / 88888888` with SSH open.

## Quick start

You need: the board, a **5V/5A** USB-C PSU (a PC USB port will cause boot loops), a ≥16 GB brand-name microSD, a card reader, an Ethernet cable. A Micro-USB data cable for the 115200 8N1 serial console is strongly recommended.

```text
1. verify    sha256sum -c checksums.txt
2. flash     balenaEtcher / Rufus, pick the .img.xz directly
3. boot      insert card, apply power, wait ~30 s
4. login     http://192.168.10.1   root / 88888888
5. uplink    LuCI → Network → Wireless → wan_sta → set your SSID/password
             or: wifi-connect "SSID" "password"
```

Until step 5 the LAN works but there is **no internet** — the factory STA SSID is the placeholder `xxx`.

The on-board Ethernet port is **LAN only**. Uplink is WiFi STA; a USB gigabit NIC is bridged into LAN by default too, not used as WAN.

## Hardware

| Item     | Spec                                                                |
| -------- | ------------------------------------------------------------------- |
| SoC      | D-Robotics Sunrise 5, 8× Cortex-A55 @1.5 GHz                        |
| RAM      | 6.91 GiB                                                            |
| Ethernet | 1× hobot_gmac (RTL8211F), gigabit                                   |
| WiFi     | AIC8800D80 (SDIO, 5 GHz 802.11ac, concurrent AP + STA)              |
| USB      | 4 ports via hub; AX88179 / RTL8153 / ASIX / DM9601 drivers built in |
| Storage  | microSD boot (on-board NAND holds miniboot only)                    |
| Console  | Micro-USB UART, 115200 8N1                                          |

## Features

- **Concurrent WiFi**: `wan0` STA uplink + `wlan0` AP (`RDK-X5-AP`), two channels on one radio (STA 149/80 MHz + AP 36/20 MHz measured), both managed by netifd and editable in LuCI
- **Single bridge**: `eth0` + USB `eth1` + `wlan0` all bridged into `br-lan`; USB NICs hot-plug into the bridge
- **Dynamic NAT**: `rdk-nat` picks the egress interface from the default route, so changing uplink needs no script edit
- **Firewall**: `iptables-legacy`; WAN input allows DHCP/ICMP only, FORWARD default DROP
- **Chinese LuCI** with the overview page showing wireless ports too
- **Latency tuning**: WiFi power save off on both vifs; NAT overhead ≈1 ms; board-to-upstream ping 43.5 → 7.6 ms average
- **opkg works** (uhttpd CGI timeout raised to 300 s)

## Defaults

| Item   | Value                            |
| ------ | -------------------------------- |
| LuCI   | `http://192.168.10.1`            |
| Login  | `root` / `88888888`              |
| AP     | `RDK-X5-AP` / `88888888` (5 GHz) |
| Uplink | placeholder `xxx` — change it    |
| DHCP   | `192.168.10.100–249`             |

## Known limitations

| Symptom                                    | Cause                                                                                             |
| ------------------------------------------ | ------------------------------------------------------------------------------------------------- |
| `fw4` / `nft` / SQM / offload unavailable  | vendor kernel lacks `NF_TABLES_INET` and `NFT_SET_*`; LuCI firewall **config page has no effect** |
| `eth0` reports 100 Mbit                    | vendor MAC driver misreads PHY; link is actually 1 Gbit (165 Mbit measured)                       |
| Wireless page shows no associated stations | AIC driver has no `dump_station` in STA mode; use `iw dev wan0 link` (AP mode is fine)            |
| `opkg update` takes ~90 s                  | pulling 6 indexes over WiFi uplink                                                                |
| Soft reboot kills the board                | miniboot cannot re-init the SD card; power-cycle                                                  |

Build instructions: [docs/BUILD.md](docs/BUILD.md) (Chinese). Flashing guide: [docs/FLASHING.md](docs/FLASHING.md) (Chinese).

## Credits & disclaimer

- OpenWrt / LuCI: GPL-2.0
- Vendor kernel, AIC8800 driver and firmware: © D-Robotics
- netifd patch based on OpenWrt 24.10 (`7901e66`)

Unofficial firmware, not affiliated with D-Robotics or the OpenWrt project. Flash at your own risk; for personal and home-lab use only.
