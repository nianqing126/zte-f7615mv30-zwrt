#!/bin/bash
# =====================================================================
# diy-part1.sh —— 在 `./scripts/feeds install -a` 之后、`make defconfig` 之前执行
# 用途：调整 feeds 源、添加自定义软件源等“预处理”操作。
# 本脚本工作目录为 ZWRT 源码根目录（openwrt/）。
# =====================================================================
set -e

echo "[diy-part1] 预处理开始（$(date '+%F %T')）"

# ---------------------------------------------------------------------
# 示例：如需加速 feeds 拉取，可取消下面注释替换为镜像源（按需自行验证可用性）
# sed -i 's#https://git.openwrt.org/feed/openwrt-packages.git#https://mirrors.tuna.tsinghua.edu.cn/git/openwrt/packages.git#' feeds.conf.default
# sed -i 's#https://github.com/openwrt/luci.git#https://mirrors.tuna.tsinghua.edu.cn/git/openwrt/luci.git#' feeds.conf.default
# ---------------------------------------------------------------------

# 兼容：若官方种子配置未写入新版设备符号，这里补一行（新旧格式都置位更稳妥）
grep -q 'CONFIG_TARGET_DEVICE_zte_zx279133_DEVICE_zte_f7615mv30=y' .config || \
  echo 'CONFIG_TARGET_DEVICE_zte_zx279133_DEVICE_zte_f7615mv30=y' >> .config


# ---------------------------------------------------------------------
# 上游 issue #297 修复：保留 MT7916 WOE 0-CPU 无线硬件卸载
# （mt7915e zte_woe_en 保持 true），仅关闭 ZX279133 硬件 BA Reorder 引擎；
# WOE RX 走 PPU D-16b 顺序路径，由 mac80211 软件完成 BA 重排。
# 注意：替换必须严格保持 2 行，不能改变 200 补丁新增文件 hunk 的行数。
# 若上游改动锚点，默认直接报错中止，避免静默编出带硬件 Reorder 的问题固件；
# 如需按上游原样编译，可设置 ZWRT_KEEP_HW_REORDER=1。
# ---------------------------------------------------------------------
WOE_PATCH="package/kernel/mt76/patches/200-zte-mt7915-woe-0cpu-offload.patch"
if [ "${ZWRT_KEEP_HW_REORDER:-0}" != "1" ]; then
    if [ ! -f "$WOE_PATCH" ]; then
        echo "错误：#297 修复找不到 $WOE_PATCH（上游可能调整了补丁路径）" >&2
        exit 1
    fi
    python3 - "$WOE_PATCH" <<'PYEOF_WOE'
import sys
path = sys.argv[1]
with open(path, "r", encoding="utf-8") as f:
    src = f.read()
old = (
    "+\tif (!zte_woe_reorder_init(true, ZTE_WOE_REORDER_DEFAULT_BAIDS))\n"
    "+\t\tctx->reorder_ready = true;\n"
)
new = (
    "+\tif (!zte_woe_reorder_init(false, 0U)) /* #297: keep WOE, skip HW BA reorder */\n"
    "+\t\tctx->reorder_ready = false;\n"
)
if old in src:
    with open(path, "w", encoding="utf-8") as f:
        f.write(src.replace(old, new, 1))
    print("==> WOE #297 fix: zte_woe_en stays true, HW BA reorder disabled")
elif new in src:
    print("==> WOE #297 fix: already applied")
else:
    print("ERROR: #297 WOE reorder_init hook not found (upstream changed 200 patch).", file=sys.stderr)
    print("       Refusing to build WOE-enabled kernel with broken HW BA reorder.", file=sys.stderr)
    print("       Re-check 200-zte-mt7915-woe-0cpu-offload.patch or set ZWRT_KEEP_HW_REORDER=1 intentionally.", file=sys.stderr)
    sys.exit(1)
PYEOF_WOE
fi

echo "[diy-part1] 预处理完成"
