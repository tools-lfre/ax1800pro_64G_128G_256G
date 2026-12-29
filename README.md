# AX1800 Pro 64G/128G/256G 一键扩容（extroot）

适用设备：京东云无线宝「亚瑟 / 雅典娜」（`JDCloud RE-SS-01`，AX1800 Pro）等 `squashfs + overlay` 的 OpenWrt / LibWrt 固件，eMMC 容量 64G / 128G / 256G 自动识别。

把大容量 `storage` 分区（通常是 `/dev/mmcblk0p27`）挂载为 `/overlay`，让 LuCI「系统 → 软件包」的磁盘空间从默认约 25 MiB 变为整块大分区。

## 一键脚本链接

- 直链：<https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/openwrt-extroot.sh>
- 备用镜像（国内网络）：<https://gh-proxy.com/https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/openwrt-extroot.sh>

## 一键执行（刷机 → 联网 → SSH 登录 → 执行）

```sh
wget -qO /tmp/extroot.sh https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/openwrt-extroot.sh && sh /tmp/extroot.sh --yes
```

若直链拉不动，把 `wget` 的地址换成上面的备用镜像即可。执行完会自动重启，重启后验证：

```sh
sh /tmp/extroot.sh --verify
df -h / /overlay
```

预期：`/overlay` 指向 `/dev/mmcblk0p27`（ext4），`/` 与 `/overlay` 容量约 64G / 128G / 256G，LuCI「软件包」页面同步显示大容量。

## 脚本做了什么

1. 兼容 `apk`（新版本）与 `opkg`（老版本），仅在缺失时安装 `block-mount`、`e2fsprogs`、`blkid`、`kmod-fs-ext4`。
2. 自动识别 `storage` 分区：优先 `PARTLABEL=storage`，兜底选 `/dev/mmcblk0` 上 ≥32GiB 的最大分区（排除当前 `/`、`/rom`、`/overlay`），因此 64G / 128G / 256G 共用同一套脚本，无需按容量分支。
3. 基线备份到 `/tmp/extroot-baseline/`（`sysupgrade -b` 配置备份 + `df`/`mount`/`block info`/`fstab` 快照）。
4. 禁用该分区原有 `/mnt/mmcblk0p27` 自动挂载项并卸载，然后 `mkfs.ext4 -F -L extroot`。
5. 用 `tar -C /overlay -cf - . | tar -C <mnt> -xf -` 迁移当前 overlay（保留 `.fs_state` 等隐藏文件、软链与权限）。
6. 写入 `/etc/config/fstab`：`fstab.extroot`（UUID → `/overlay`，启用）+ `fstab.rwm`（原内部 overlay → `/rwm`，便于回退），最后 `reboot`。

## 参数

| 参数 | 说明 |
|---|---|
| `--yes` | 跳过交互确认（真"一键"，会清空目标分区） |
| `--keep-data` | 不格式化，仅迁移 `/overlay`（仅当确认分区无 `upper`/`work` 冲突时使用） |
| `--dev=/dev/mmcblk0p27` | 手动指定分区，默认自动识别 |
| `--no-reboot` | 配置完成后不自动重启 |
| `--verify` | 重启后运行，输出扩容验证结果 |
| `-h` / `--help` | 查看帮助 |

不加 `--yes` 时，脚本会先打印目标分区、容量、当前挂载与操作模式，要求输入 `YES` 才继续。重复执行时若检测到 `/overlay` 已在外部设备上，会直接退出，避免误清空。

## 执行前必读

- **默认模式会格式化 `storage` 分区，该分区全部数据不可恢复**。执行前请确认其中无需要保留的数据；如需保留，先备份或用 `--keep-data`。
- 基线备份放在 `/tmp`（内存盘），重启即失；如有重要配置请先 `scp` 下载到电脑。
- 刷机后首次执行需确保设备已联网（apk/opkg 源可达），否则缺组件时自动安装会失败。
- 若重启后 `/overlay` 仍为 25 MiB，检查 `logread | grep -i extroot` 与 `/etc/config/fstab`；必要时设 `uci set fstab.@global[0].delay_root='15'` 后再重启。

## 回退

```sh
# 删除 extroot 条目，回到原内部 overlay
uci -q delete fstab.extroot
uci commit fstab
reboot
```

需要恢复配置备份时，用基线包 `sysupgrade -r /tmp/extroot-baseline/config-baseline-<日期>.tar.gz`（注意 `/tmp` 重启清空，需提前下载留存）。原内部 overlay 也可在 `/rwm` 下访问。

## 基线

- 已验证版本标签：`baseline-v1`（对应 `openwrt-extroot.sh` 初始提交 `0a73de3`，SHA256 `b1011fb930b9194de74dd6859f26545af16181af96b51d7eae53bba9da738117`）。
