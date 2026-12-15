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

echo "[diy-part1] 预处理完成"
