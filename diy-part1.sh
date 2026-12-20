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
# 默认：跟随上游（硬件 BA Reorder 开启，依赖上游 e8e63f4f56 的 watchdog/遥测加固）。
# 如需关闭硬件 BA Reorder（回退到旧的稳定方案），设置 ZWRT_KEEP_HW_REORDER=0。
# 替换严格保持 5 行，与上游新锚点行数一致，确保 hunk 行数不变。
# ---------------------------------------------------------------------
WOE_PATCH="package/kernel/mt76/patches/200-zte-mt7915-woe-0cpu-offload.patch"
if [ "${ZWRT_KEEP_HW_REORDER:-1}" != "1" ]; then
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
    "+\tif (!zte_woe_reorder_init(true,\n"
    "+\t\t\t\t  totalram_pages() <= MT7915_ZTE_WOE_LOWMEM_PAGES ?\n"
    "+\t\t\t\t  ZTE_WOE_REORDER_DEFAULT_BAIDS :\n"
    "+\t\t\t\t  ZTE_WOE_REORDER_MAX_BAIDS))\n"
    "+\t\tctx->reorder_ready = true;\n"
)
new = (
    "+\tif (!zte_woe_reorder_init(false, 0U)) /* #297: keep WOE, skip HW BA reorder */\n"
    "+\t\tctx->reorder_ready = false;\n"
    "+\t\t/* upstream dynamic BAID selection removed for #297 */\n"
    "+\t\t/* (kept 5 lines to preserve new-file hunk line count) */\n"
    "+\t\t(void)0;\n"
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
    print("       Re-check 200-zte-mt7915-woe-0cpu-offload.patch or check upstream 200 patch anchor.", file=sys.stderr)
    sys.exit(1)
PYEOF_WOE
fi

echo "[diy-part1] 预处理完成"
