#!/bin/sh
# =====================================================================
# AX1800 Pro（京东云亚瑟/雅典娜 JDCloud RE-SS-01）U-Boot 联网下载脚本 · 国内网络版
# 替代 telnet + 局域网 172.16.20.50 上传：设备联网后直接下载到 /tmp
# 仅负责下载与校验，不自动刷写 U-Boot；刷写仍按原流程操作，期间不要断电。
#
# 一键执行：
#   wget -qO /tmp/uboot-cn.sh https://gh-proxy.com/https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/uboot-cn.sh && sh /tmp/uboot-cn.sh
# 参数：
#   --out=PATH  自定义输出路径（默认 /tmp/uboot-ipq60xx-emmc-jdcloud_re-ss-01-260102.153309.bin）
#   -h|--help   查看帮助
# =====================================================================

set -u

FILE="uboot-ipq60xx-emmc-jdcloud_re-ss-01-260102.153309.bin"
EXPECT_SIZE=655360
EXPECT_SHA256="0fb6879f2bdb1bdc48f0dbcbbd8383ef3328f88c957601ce1e2363ffec647311"
OUT="/tmp/$FILE"

RED='\033[1;31m'
NC='\033[0m'
warn_red() { printf '%b\n' "${RED}$*${NC}"; }
log() { echo "[$(date '+%F %T')] $*"; }
die() { echo "[$(date '+%F %T')] ERROR: $*" >&2; exit 1; }

for arg in "$@"; do
  case "$arg" in
    --out=*) OUT="${arg#--out=}" ;;
    -h|--help) sed -n '2,/^# =====/p' "$0"; exit 0 ;;
    *) die "未知参数: $arg" ;;
  esac
done

URLS="https://gh-proxy.com/https://raw.githubusercontent.com/tools-lfre/ax1800pro_64G_128G_256G/main/uboot-ipq60xx-emmc-jdcloud_re-ss-01-260102.153309.bin
https://cdn.jsdelivr.net/gh/tools-lfre/ax1800pro_64G_128G_256G@main/uboot-ipq60xx-emmc-jdcloud_re-ss-01-260102.153309.bin"

warn_red "⚠️ 本脚本只下载与校验 U-Boot，不会自动刷写；刷写有变砖风险，请按原有流程操作，期间一定不要断电！"

if command -v wget >/dev/null 2>&1; then
  DL="wget"
elif command -v curl >/dev/null 2>&1; then
  DL="curl"
else
  die "未找到 wget 或 curl，请确认设备已联网"
fi
log "下载工具: $DL | 输出路径: $OUT"

TMPOUT="$OUT.part"
ok=0
for url in $URLS; do
  log "尝试下载: $url"
  rm -f "$TMPOUT"
  if [ "$DL" = "wget" ]; then
    wget -q -T 20 -t 2 -O "$TMPOUT" "$url" || { log "WARN: 该地址下载失败"; continue; }
  else
    curl -fsSL --connect-timeout 20 --retry 2 -o "$TMPOUT" "$url" || { log "WARN: 该地址下载失败"; continue; }
  fi
  size="$(wc -c < "$TMPOUT" | tr -d ' ')"
  if [ "$size" != "$EXPECT_SIZE" ]; then
    log "WARN: 文件大小 $size 字节，不等于 $EXPECT_SIZE，已丢弃"
    continue
  fi
  if command -v sha256sum >/dev/null 2>&1; then
    sum="$(sha256sum "$TMPOUT" | awk '{print $1}')"
    if [ "$sum" != "$EXPECT_SHA256" ]; then
      log "WARN: SHA256 不匹配（$sum），已丢弃"
      continue
    fi
  else
    log "WARN: 设备无 sha256sum，仅完成大小校验"
  fi
  ok=1
  break
done

[ "$ok" = 1 ] || { rm -f "$TMPOUT"; die "全部下载地址均失败或校验不通过，请检查网络/镜像"; }
mv -f "$TMPOUT" "$OUT"
sum_now="$(sha256sum "$OUT" 2>/dev/null | awk '{print $1}' || true)"
log "下载完成并校验通过：$OUT"
log "大小: $(wc -c < "$OUT" | tr -d ' ') B | SHA256: ${sum_now:-（未计算）}"
echo
warn_red "下一步：沿用原有 telnet 流程刷写该 U-Boot；刷写与重启期间一定不要断电！"
