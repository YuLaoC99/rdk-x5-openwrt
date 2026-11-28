s = open("HANDOFF.md", encoding="utf-8").read()
s = s.replace("> 最后更新：2026-11-28 14:50", "> 最后更新：2026-11-28 18:10")
anchor = "## 八、待办"
revert = """## 回退记录（2026-11-28 18:10）

应要求回退到修订 8 等效状态（无 Docker 的验证稳定版）：

- `out/rdk-x5-openwrt-v10-router.img` = 回退重建版（SHA256
  `494fe6bc733353b8adf878b4f9790e1d94630bf5cce692fc19651846202bd430`，
  与修订 8 同内容——构建非字节级确定所以哈希不同），烧卡即回到稳定态
- `out/versions/`：`r8-stable`（回退稳定版）+ `r9`（Docker 试验版，
  含已知 dockerd 参数缺陷）——滚动保留最新 3 个
- `out/release/` 已冻结（含 209a74ad 缺陷构建，勿刷写）

**Docker 重做指引**（材料都在 `build/`）：docker-static.tgz + 4 个 ipk 已下载；
init 脚本已验证 dd-MBR 方案可行；**唯一遗留 = dockerd 启动参数传递**——
`procd_set_param args` 不是有效键，参数必须并入 `procd_set_param command` 一行
（修正版 init 脚本在 `build/luci-debug/` 旁可恢复，重做时恢复到 files/）。
另：Windows 上 python 文本模式编辑会把 files/tools 的文件写成 CRLF，
导致 VM 上 shell 脚本报 pipefail 错——已全部转回 LF，后续编辑注意。

"""
if "## 回退记录" not in s:
    s = s.replace(anchor, revert + anchor)
open("HANDOFF.md", "w", encoding="utf-8", newline="\n").write(s)
print("HANDOFF updated, lines:", s.count(chr(10)) + 1)
