#!/bin/sh
# =====================================================================
# OpenWrt / LibWrt extroot 一键扩容脚本
# 适用：京东云无线宝 亚瑟/雅典娜 (JDCloud RE-SS-01) 等 squashfs+overlay 设备
# 自动识别 64G / 128G / 256G eMMC 的 storage 分区，挂载为 /overlay，
# 使 LuCI「软件包」磁盘空间变为大分区容量。
#
# 一键执行（刷机后、SSH 登录，按网络环境任选其一）：
#   国际网络：wget -qO /tmp/extroot.sh https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/onekey-international.sh && sh /tmp/extroot.sh --yes
#   国内网络：wget -qO /tmp/extroot.sh https://gh-proxy.com/https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/onekey-cn.sh && sh /tmp/extroot.sh --yes
# 脚本运行本身不需要联网（不依赖 blkid，UUID 通过 block info 获取）。
# ⚠️ 格式化根据硬盘大小可能需要 3-5 分钟，请耐心等待；脚本完成会自动重启路由器，期间一定不要断电！
#
# 参数：
#   --yes        跳过交互确认（真正的"一键"，会清空目标分区）
#   --keep-data  不格式化目标分区，仅迁移 /overlay（需确认分区无 upper/work 冲突）
#   --dev=PATH   手动指定分区，默认自动识别
#   --no-reboot  配置完成后不自动重启
#   --verify     重启后运行，输出扩容验证结果
#   -h|--help    帮助
# =====================================================================

set -u

YES=0
KEEP_DATA=0
NO_REBOOT=0
VERIFY=0
FORCE_DEV=""

log()  { echo "[$(date '+%F %T')] $*"; }
die()  { echo "[$(date '+%F %T')] ERROR: $*" >&2; exit 1; }
RED='\033[1;31m'
NC='\033[0m'
warn_red() { printf '%b\n' "${RED}$*${NC}"; }

for arg in "$@"; do
  case "$arg" in
    --yes)       YES=1 ;;
    --keep-data) KEEP_DATA=1 ;;
    --no-reboot) NO_REBOOT=1 ;;
    --verify)    VERIFY=1 ;;
    --dev=*)     FORCE_DEV="${arg#--dev=}" ;;
    -h|--help)   sed -n '2,26p' "$0"; exit 0 ;;
    *)           die "未知参数: $arg" ;;
  esac
done

if [ "$VERIFY" = 1 ]; then
  log "=== 扩容后验证 ==="
  df -h / /overlay
  echo
  mount | grep -E ' /overlay | overlayfs' || true
  echo
  log "extroot 相关日志："
  logread 2>/dev/null | grep -i extroot || echo "（无 extroot 报错）"
  OVERLAY_DEV="$(awk '$2=="/overlay"{print $1;exit}' /proc/mounts)"
  case "$OVERLAY_DEV" in
    /dev/mmcblk0*|/dev/sda*|/dev/nvme*) log "PASS: /overlay 已切换到外部设备 $OVERLAY_DEV" ;;
    *) log "WARN: /overlay 仍为 $OVERLAY_DEV，可能未生效，请检查 /etc/config/fstab" ;;
  esac
  exit 0
fi

warn_red "============================================================"
warn_red "⚠️  重要提醒：格式化耗时取决于硬盘大小，慢时需要 3-5 分钟，"
warn_red "    请耐心等待脚本执行完成；完成后会自动重启路由器，"
warn_red "    期间一定不要断电！"
warn_red "============================================================"

# ---------- 1. 环境检查 ----------
[ "$(id -u)" = "0" ] || die "必须用 root 执行"
[ -f /etc/openwrt_release ] || die "未检测到 OpenWrt/LibWrt 系统"

# 已扩容则直接退出，避免重复执行把数据清空
CURRENT_OVERLAY="$(awk '$2=="/overlay"{print $1;exit}' /proc/mounts)"
case "$CURRENT_OVERLAY" in
  /dev/mmcblk0p*|/dev/sda*|/dev/nvme*)
    log "检测到 /overlay 已在外部设备 $CURRENT_OVERLAY，无需重复扩容。"
    exit 0 ;;
esac

# 包管理器与依赖（apk 新版本 / opkg 老版本自动兼容）
if command -v apk >/dev/null 2>&1; then
  PKG="apk"
elif command -v opkg >/dev/null 2>&1; then
  PKG="opkg"
else
  PKG="none"
fi
log "包管理器: $PKG"

# 仅依赖 block-mount 与 e2fsprogs；blkid 为可选（用 block info 替代，避免无国际网时装包失败）
need_install=""
command -v block   >/dev/null 2>&1 || need_install="$need_install block-mount"
command -v mkfs.ext4 >/dev/null 2>&1 || need_install="$need_install e2fsprogs"
grep -q 'ext4' /proc/filesystems 2>/dev/null || need_install="$need_install kmod-fs-ext4"
if [ -n "$need_install" ]; then
  log "安装缺失组件:$need_install"
  if [ "$PKG" = "apk" ]; then
    apk update >/dev/null 2>&1 || die "apk update 失败（无国际网时请先换国内源：sed -i 's#dl.openwrt.org#mirrors.tuna.tsinghua.edu.cn/openwrt#g' /etc/apk/repositories，或手动安装 ${need_install}）"
    apk add $need_install || die "apk add 失败"
  else
    opkg update >/dev/null 2>&1 || die "opkg update 失败（无国际网时请先换国内源，或手动安装 ${need_install}）"
    opkg install $need_install || die "opkg install 失败"
  fi
fi

# ---------- 2. 自动识别大存储分区（不依赖 64G/128G/256G 硬编码） ----------
DEV="$FORCE_DEV"
if [ -z "$DEV" ]; then
  # 优先使用 PARTLABEL=storage（亚瑟/雅典娜原厂分区表），用 block info 解析，无需 blkid
  DEV="$(block info 2>/dev/null | sed -n 's/^\(\/dev\/[^:]*\):.*PARTLABEL="storage".*/\1/p' | head -1 || true)"
fi
if [ -z "$DEV" ] && command -v blkid >/dev/null 2>&1; then
  DEV="$(blkid -t PARTLABEL=storage -o device 2>/dev/null | head -1 || true)"
fi
if [ -z "$DEV" ]; then
  # 回退：在 /dev/mmcblk0 上找容量 >= 32GiB 的最大分区，跳过当前系统/overlay
  BEST=""
  BEST_SIZE=0
  for p in /sys/block/mmcblk0/mmcblk0p*/size; do
    [ -r "$p" ] || continue
    part="/dev/$(basename "$(dirname "$p")")"
    [ -b "$part" ] || continue
    [ "$part" = "$CURRENT_OVERLAY" ] && continue
    [ "$part" = "$(awk '$2=="/"{print $1;exit}' /proc/mounts)" ] && continue
    [ "$part" = "$(awk '$2=="/rom"{print $1;exit}' /proc/mounts)" ] && continue
    sectors="$(cat "$p")"
    bytes=$((sectors * 512))
    [ "$bytes" -ge 34359738368 ] || continue
    if [ "$bytes" -gt "$BEST_SIZE" ]; then
      BEST_SIZE="$bytes"
      BEST="$part"
    fi
  done
  DEV="$BEST"
fi

[ -n "$DEV" ] && [ -b "$DEV" ] || die "未识别到 >=32GiB 的 storage 分区；如分区未创建请先建分区，或用 --dev=/dev/mmcblk0p27 指定"
case "$DEV" in
  /dev/mmcblk0p*|/dev/sda*|/dev/nvme*) ;;
  *) die "拒绝操作非预期设备: $DEV" ;;
esac
[ "$DEV" != "$CURRENT_OVERLAY" ] || die "目标分区与当前 /overlay 相同"

SIZE_BYTES=$(( $(cat /sys/block/mmcblk0/$(basename "$DEV")/size 2>/dev/null || echo 0) * 512 ))
SIZE_GIB=$(( SIZE_BYTES / 1073741824 ))
MOUNT_NOW="$(awk -v d="$DEV" '$1==d{print $2;exit}' /proc/mounts)"
log "识别到存储分区: $DEV (约 ${SIZE_GIB} GiB)，当前挂载: ${MOUNT_NOW:-无}"

# ---------- 3. 基线备份（不放在目标分区上） ----------
BASE_DIR=/tmp/extroot-baseline
mkdir -p "$BASE_DIR"
{
  echo "=== date ==="; date
  echo "=== df -h ==="; df -h
  echo "=== mount ==="; mount
  echo "=== block info ==="; block info
  echo "=== fstab ==="; cat /etc/config/fstab 2>/dev/null
  echo "=== /overlay ==="; ls -la /overlay
} > "$BASE_DIR/baseline.txt"
sysupgrade -b "$BASE_DIR/config-baseline.tar.gz" >/dev/null 2>&1 || log "WARN: sysupgrade -b 未成功，请手动备份配置"
log "基线已保存到 $BASE_DIR（/tmp 为内存盘，重启清空；如有重要配置请先 scp 下载到电脑）"

# ---------- 4. 二次确认 ----------
if [ "$YES" != 1 ]; then
  echo
  echo "即将把 $DEV (约 ${SIZE_GIB} GiB) 设为 /overlay（extroot）。"
  if [ "$KEEP_DATA" = 1 ]; then
    echo "模式：保留数据，仅迁移 /overlay（不格式化）。"
  else
    echo "⚠️  模式：格式化 $DEV，该分区现有数据将全部清空！"
  fi
  printf '确认请输入 YES 继续（其他任意输入取消）: '
  read -r ans
  [ "$ans" = "YES" ] || die "用户取消"
fi

# ---------- 5. 禁用该分区的旧自动挂载并卸载 ----------
TARGET_MNT="/mnt/$(basename "$DEV")"
for s in $(uci -q show fstab 2>/dev/null | sed -n 's/^fstab\.\([^.]*\)\.target=.*/\1/p'); do
  t="$(uci -q get "fstab.$s.target" 2>/dev/null || true)"
  if [ "$t" = "$TARGET_MNT" ] || [ "$t" = "/overlay" ]; then
    uci -q set "fstab.$s.enabled=0"
  fi
done
uci commit fstab

if [ -n "$MOUNT_NOW" ]; then
  log "卸载 $DEV ($MOUNT_NOW)"
  umount "$MOUNT_NOW" || die "卸载失败，请先停止占用该分区的服务"
fi
grep -q "^$DEV " /proc/mounts && die "$DEV 仍处于挂载状态，已终止"

# ---------- 6. 格式化并迁移 /overlay ----------
if [ "$KEEP_DATA" != 1 ]; then
  warn_red "⚠️  正在格式化 $DEV：根据硬盘大小可能需要 3-5 分钟，请耐心等待；脚本完成后会自动重启路由器，期间一定不要断电！"
  log "格式化 $DEV 为 ext4 ..."
  mkfs.ext4 -F -L extroot "$DEV" >/dev/null || die "mkfs.ext4 失败"
fi

TMPMNT=/tmp/extroot-migrate
mkdir -p "$TMPMNT"
mount -t ext4 "$DEV" "$TMPMNT" || die "挂载 $DEV 到 $TMPMNT 失败"
log "迁移 /overlay 到 $DEV（保留隐藏文件/软链/权限）"
tar -C /overlay -cf - . | tar -C "$TMPMNT" -xf - || die "复制 /overlay 失败"
mkdir -p "$TMPMNT/upper" "$TMPMNT/work"
sync

# ---------- 7. 写入 extroot 配置 ----------
UUID="$(block info 2>/dev/null | sed -n "s#^$DEV:.*UUID=\"\([^\"]*\)\".*#\1#p" | head -1 || true)"
if [ -z "$UUID" ] && command -v blkid >/dev/null 2>&1; then
  UUID="$(blkid -s UUID -o value "$DEV" 2>/dev/null || true)"
fi
ORIG="$(block info 2>/dev/null | sed -n -e '/MOUNT="\S*\/overlay"/s/:\s.*$//p')"
[ -n "$ORIG" ] || ORIG="$CURRENT_OVERLAY"

uci -q delete fstab.extroot
uci set fstab.extroot='mount'
if [ -n "$UUID" ]; then
  uci set fstab.extroot.uuid="$UUID"
else
  log "未取到 UUID，改用设备路径 $DEV"
  uci set fstab.extroot.device="$DEV"
fi
uci set fstab.extroot.target='/overlay'
uci set fstab.extroot.enabled='1'

uci -q delete fstab.rwm
uci set fstab.rwm='mount'
uci set fstab.rwm.device="$ORIG"
uci set fstab.rwm.target='/rwm'
uci set fstab.rwm.enabled='1'
uci commit fstab

log "fstab 配置完成："
cat /etc/config/fstab

umount "$TMPMNT"
rmdir "$TMPMNT" 2>/dev/null || true
sync
log "完成！重启后生效（验证：sh 本脚本 --verify）"
if [ "$NO_REBOOT" != 1 ]; then
  log "3 秒后重启 ..."
  sleep 3
  reboot
fi
