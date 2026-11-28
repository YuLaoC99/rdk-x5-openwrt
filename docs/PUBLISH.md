# 发布到 GitHub

> 面向仓库所有者。所有命令都在仓库根目录执行。

## 0. 发布前需要准备的信息

| 项 | 用途 | 示例 |
|---|---|---|
| GitHub 用户名 / 组织名 | 仓库地址（已填 `YuLaoC99/rdk-x5-openwrt`） | `YuLaoC99` |
| 仓库名 | 同上 | `rdk-x5-openwrt` |
| 许可证选择 | 已放 GPL-2.0（`LICENSE`），若改协议需同步 README | GPL-2.0 |
| Release 标签 | 资产文件名与文档已按 `v10-r8` 写 | `v10-r8` |
| 是否预发布 | 首次公开发布建议不勾 pre-release | — |
| 仓库描述 / topics | GitHub 仓库信息 | `openwrt`, `rdk-x5`, `router`, `drobotics` |

## 1. 替换占位符（已完成）

仓库地址已指向 `YuLaoC99/rdk-x5-openwrt`，`README.md` / `README.en.md` / `docs/FLASHING.md` / `docs/FAQ.md` 里的链接都是真实地址。

若日后 fork 或改名，用下面这条批量替换：

```sh
# Linux / macOS / Git Bash
grep -rl 'YuLaoC99/rdk-x5-openwrt' . --include='*.md' \
  | xargs sed -i 's#YuLaoC99/rdk-x5-openwrt#<新用户名>/<新仓库名>#g'
```

## 2. 建立仓库

**网页**：GitHub → New repository → 名称 `rdk-x5-openwrt` → **不要**勾选 "Add a README"（本地已有）→ Create。

**命令行**：

```sh
gh repo create rdk-x5-openwrt --public --source=. --remote=origin --push
```

## 3. 提交前检查

本地仓库**已初始化并暂存好了**（74 个文件，约 5.7 MB）。`git init -b main` 与 `git add -A` 不用再跑；若你换了目录重新开始，才需要执行。

仓库里**不能有**大文件。`.gitignore` 已排除 `out/`、`*.img*`、`vendor-firmware/`、`HANDOFF.md`、`attic/`，`.gitattributes` 强制全仓 LF（否则脚本到 Linux 上会因 CRLF 报 `pipefail` 错）。核对命令：

```sh
git status --short
git ls-files | wc -l                                   # 应为 74
git ls-files -s | awk '{print $2}' | git cat-file --batch-check='%(objectsize)' \
  | awk '{s+=$1} END {printf "repo %.2f MB\n", s/1048576}'   # 应约 5.7 MB
git ls-files --eol -- '*.sh' '*.py' | awk '{print $1}' | sort -u   # 应只有 i/lf
```

`HANDOFF.md`（含内网 IP、VM 账号、串口口座）、`AI提示词.txt`、`0X-*.md` 是内部资料，**不要提交**。它们已写进 `.gitignore`；若之前误提交过，用 `git rm --cached` 撤出并清理历史。

## 4. 提交与推送

```sh
git commit -m "feat: RDK X5 OpenWrt 路由器固件 v10-r8（镜像见 Release）"
git remote add origin https://github.com/<你的用户名>/rdk-x5-openwrt.git
git push -u origin main
```

## 5. 创建 Release 并上传镜像

镜像 391 MB，**必须走 Release 附件**（>100MB 不能进 git）。

**命令行**：

```sh
gh release create v10-r8 \
  --title "v10-r8 — RDK X5 OpenWrt 路由器固件（稳定版）" \
  --notes-file RELEASE_NOTES.md \
  out/versions/rdk-x5-openwrt-v10-router-20261128.img.xz \
  checksums.txt
```

**网页**：Releases → Draft a new release → Tag `v10-r8` → 标题同上 → 描述粘贴 `RELEASE_NOTES.md` 内容 → 附件拖入 `.img.xz` 和 `checksums.txt` → Publish。

## 6. 发布后验证

1. 用无痕窗口打开仓库，确认 README 里 Releases 链接指向正确页面
2. 从 Release 下载 `.img.xz` 与 `checksums.txt`，执行 `sha256sum -c checksums.txt` 应输出 `OK`
3. 检查仓库首页文件树里**没有** `out/`、`*.img`、`HANDOFF.md`
4. 用手机看一次 README，确认表格没有撑破页面

## 7. 后续版本

| 动作 | 命令 |
|---|---|
| 出新镜像 | `sudo env VENDOR_IMG=... bash tools/make-image.sh` |
| 缩容 | `sudo bash tools/shrink-image.sh out/xxx.img 1024` |
| 打包 | `bash tools/package-img.sh out/xxx.img r9` |
| 更新校验 | 用 `out/versions/xxx.checksums.txt` 覆盖根目录 `checksums.txt`，并改文件名 |
| 发版 | `gh release create v10-r9 --notes-file RELEASE_NOTES.md out/versions/xxx.img.xz checksums.txt` |

发布前把 `RELEASE_NOTES.md` 的版本号、变更、哈希更新一遍。
