# AX1800 Pro 64G/128G/256G 一键扩容（extroot）

适用设备：京东云无线宝「亚瑟 / 雅典娜」（`JDCloud RE-SS-01`，AX1800 Pro）等 `squashfs + overlay` 的 OpenWrt / LibWrt 固件，eMMC 容量 64G / 128G / 256G 自动识别。

把大容量 `storage` 分区（通常是 `/dev/mmcblk0p27`）挂载为 `/overlay`，让 LuCI「系统 → 软件包」的磁盘空间从默认约 25 MiB 变为整块大分区。

> [!CAUTION]
> <img alt="⚠️ 格式化一般根据硬盘大小慢的话需要 3-5 分钟，请耐心等待执行脚本完成；脚本完成后会自动重启路由器，期间一定不要断电！" src="https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/warning-red.svg">
> **⚠️ 格式化一般根据硬盘大小慢的话需要 3-5 分钟，请耐心等待执行脚本完成；脚本完成后会自动重启路由器，期间一定不要断电！**（脚本运行时也会在 SSH 终端以红色字提示）

## U-Boot 联网下载（国际 / 国内一键脚本）

替代原先 telnet + 局域网 `http://172.16.20.50/...` 上传：设备联网后直接下载到 `/tmp`，自动校验文件大小与 SHA256。**仅下载与校验，不会自动刷写 U-Boot**；刷写仍按原 telnet 流程操作，期间一定不要断电。

- 文件：`uboot-ipq60xx-emmc-jdcloud_re-ss-01-260102.153309.bin`（655360 B / 640 KiB）
- SHA256：`0fb6879f2bdb1bdc48f0dbcbbd8383ef3328f88c957601ce1e2363ffec647311`

### 🌐 国际网络版

- 一键脚本：`uboot-international.sh` · <https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/uboot-international.sh>

```sh
wget -qO /tmp/uboot-international.sh https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/uboot-international.sh && sh /tmp/uboot-international.sh
```

### 🇨🇳 国内网络版（无国际网推荐）

- 一键脚本：`uboot-cn.sh` · <https://gh-proxy.com/https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/uboot-cn.sh>
- 备用镜像：<https://cdn.jsdelivr.net/gh/tools-lfre/ax1800pro_64G_128G_256G@main/uboot-cn.sh>

```sh
wget -qO /tmp/uboot-cn.sh https://gh-proxy.com/https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/uboot-cn.sh && sh /tmp/uboot-cn.sh
```

也可只下载不跑脚本（直链到 `/tmp`，国内镜像）：

```sh
wget -P /tmp https://gh-proxy.com/https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/uboot-ipq60xx-emmc-jdcloud_re-ss-01-260102.153309.bin
```

下载结果默认路径：`/tmp/uboot-ipq60xx-emmc-jdcloud_re-ss-01-260102.153309.bin`（与原流程一致）；自定义路径用 `sh /tmp/uboot-cn.sh --out=/tmp/xxx.bin`。

## extroot 一键扩容脚本（按网络环境二选一）

两个脚本均为**自包含完整版**，下载后直接执行，无需二次拉取；脚本执行阶段零联网（`blkid` 为可选依赖，UUID 通过 `block info` 获取；只要设备已有 `block-mount` 与 `e2fsprogs` 即可完全离线跑完）。

### 🌐 国际网络版

- 脚本：<https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/onekey-international.sh>

刷机 → 联网 → SSH 登录 → 执行：

```sh
wget -qO /tmp/extroot.sh https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/onekey-international.sh && sh /tmp/extroot.sh --yes
```

### 🇨🇳 国内网络版（无国际网推荐）

- 主镜像：<https://gh-proxy.com/https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/onekey-cn.sh>
- 备用镜像：<https://cdn.jsdelivr.net/gh/tools-lfre/ax1800pro_64G_128G_256G@main/onekey-cn.sh>

刷机 → 联网 → SSH 登录 → 执行：

```sh
wget -qO /tmp/extroot.sh https://gh-proxy.com/https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/onekey-cn.sh && sh /tmp/extroot.sh --yes
```

若镜像也拉不动，可在电脑上打开上面的脚本链接下载 `onekey-cn.sh`，`scp` 传到路由器 `/tmp/extroot.sh`，或按下面「离线粘贴执行」写入。执行完会自动重启，重启后验证：

```sh
sh /tmp/extroot.sh --verify
df -h / /overlay
```

预期：`/overlay` 指向 `/dev/mmcblk0p27`（ext4），`/` 与 `/overlay` 容量约 64G / 128G / 256G，LuCI「软件包」页面同步显示大容量。

## 脚本做了什么

1. 兼容 `apk`（新版本）与 `opkg`（老版本），仅在缺失 `block-mount` / `e2fsprogs` / `kmod-fs-ext4` 时尝试安装；**不强依赖 `blkid`**，UUID 用 `block info` 读取，避免无国际网时装包失败。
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

## 完全离线执行（连镜像都拉不动时）

在 SSH 里粘贴下面整段（把 `onekey-cn.sh` 或 `onekey-international.sh` 全文 heredoc 写入 `/tmp`），然后执行：

```sh
cat > /tmp/extroot.sh <<'EOF'
（此处粘贴 openwrt-extroot.sh 全文）
EOF
sh /tmp/extroot.sh --yes
```

## 国内 apk 源（仅当确实缺 `block` / `mkfs.ext4` 时需要）

查看当前源：`cat /etc/apk/repositories`。若指向 `dl.openwrt.org` 等国际地址，可换清华/中科大镜像：

```sh
sed -i 's#dl.openwrt.org#mirrors.tuna.tsinghua.edu.cn/openwrt#g; s#downloads.openwrt.org#mirrors.tuna.tsinghua.edu.cn/openwrt#g' /etc/apk/repositories
apk update
```

> 若 `/etc/apk/repositories` 是 LibWrt 自定义仓库地址，先不要盲改；优先确认 `command -v block mkfs.ext4` 是否已存在——通常两者都已预装，脚本无需联网即可跑完。

## 执行前必读

- **⚠️ 格式化一般根据硬盘大小慢的话需要 3-5 分钟，请耐心等待执行脚本完成；脚本完成后会自动重启路由器，期间一定不要断电！**（脚本运行时也会在 SSH 终端以红色字提示）
- **默认模式会格式化 `storage` 分区，该分区全部数据不可恢复**。执行前请确认其中无需要保留的数据；如需保留，先备份或用 `--keep-data`。
- 基线备份放在 `/tmp`（内存盘），重启即失；如有重要配置请先 `scp` 下载到电脑。
- 脚本本身不联网；只有在缺失 `block` / `mkfs.ext4` / `kmod-fs-ext4` 时才会触发 `apk update`，此时才需要可用的软件源。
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

- 已验证版本标签：`baseline-v1`（初始提交 `0a73de3`）、`baseline-v2`（提交 `03361ba`）、`baseline-v3`（提交 `b9d7cd6`）、`baseline-v4`（提交 `c250b49`，加入 U-Boot 联网下载前的已验证版本）。
- `v2` 起去掉 `blkid` 硬依赖，改用 `block info` 识别分区与读取 UUID，完全离线可执行。
- `v3` 起新增 `onekey-international.sh` / `onekey-cn.sh` 两个自包含一键脚本，并加入终端红字安全警示；`extroot-v2.sh` 与 `openwrt-extroot.sh` 保留兼容旧链接，内容同步。
- `v4` 起新增 U-Boot 镜像与 `uboot-international.sh` / `uboot-cn.sh` 两个联网下载一键脚本（带大小与 SHA256 校验，不自动刷写）。
