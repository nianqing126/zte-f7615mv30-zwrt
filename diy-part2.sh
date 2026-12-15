#!/bin/bash
# =====================================================================
# diy-part2.sh —— 在 `make defconfig` 之后、`make download` 之前执行
# 用途：增/删软件包、修改默认配置、设备校验等“后处理”操作。
# 本脚本工作目录为 ZWRT 源码根目录（openwrt/）。
# =====================================================================
set -e

echo "[diy-part2] 后处理开始（$(date '+%F %T')）"

# ---------------------------------------------------------------------
# 示例：在此追加你想要的软件包（每行一个 CONFIG_PACKAGE_xxx=y）
# 注意：新增包后需要重新 `make defconfig`，脚本末尾已包含该步骤。
# cat >> .config <<'EOF'
# CONFIG_PACKAGE_luci-app-ddns=y
# CONFIG_PACKAGE_luci-app-wireguard=y
# CONFIG_PACKAGE_curl=y
# EOF
#
# 示例：移除不需要的包
# sed -i 's/^CONFIG_PACKAGE_somepkg=y/# CONFIG_PACKAGE_somepkg is not set/' .config
# ---------------------------------------------------------------------

# ---------------------------------------------------------------------
# 将 Argon 设为 LuCI 默认主题（通过 uci-defaults 首次启动时写入配置）
# ---------------------------------------------------------------------
mkdir -p package/base-files/files/etc/uci-defaults
cat > package/base-files/files/etc/uci-defaults/99-zwrt-argon-theme <<'EOF'
#!/bin/sh
# 强制将默认主题切换为 Argon（原厂默认为 bootstrap）
uci -q set luci.main.mediaurlbase=/luci-static/argon
uci -q commit luci
exit 0
EOF
chmod +x package/base-files/files/etc/uci-defaults/99-zwrt-argon-theme
echo "[diy-part2] 已设置 Argon 为默认 LuCI 主题"

# ---------------------------------------------------------------------
# 写入固件编译时间戳到 /etc/zwrt-buildinfo（打包备注时间，可在路由器内查看）
# ---------------------------------------------------------------------
BUILD_TIME="$(date '+%Y-%m-%d %H:%M:%S %Z')"
FW_VERSION="${FW_VERSION:-$(date '+%Y%m%d-%H%M')}"
SRC_COMMIT="${SRC_COMMIT:-unknown}"
SRC_BRANCH_ACTUAL="${SRC_BRANCH_ACTUAL:-next}"
mkdir -p package/base-files/files/etc
cat > package/base-files/files/etc/zwrt-buildinfo <<EOF
ZWRT Firmware Build Info
------------------------
Version     : ${FW_VERSION}
Device      : ZTE ZXHN F7615MV30 (zte_f7615mv30)
Target      : zte/zx279133 (aarch64_cortex-a53)
Source      : fxfall/ZWRT
Branch      : ${SRC_BRANCH_ACTUAL}
Commit      : ${SRC_COMMIT}
Build Time  : ${BUILD_TIME}
Built-in    : argon theme, UPnP, IPTV(zte), Mesh(zte), FlowProxy
EOF
echo "[diy-part2] 已写入版本号 ${FW_VERSION} 与编译时间戳: ${BUILD_TIME}"

# ---------------------------------------------------------------------
# 在 LuCI「状态 -> 固件版本」原有数据末尾追加编译日期时间（北京时间）
# 渲染在 luci-mod-status 的 10_system.js：
#   [firmware, luciversion.branch].filter(Boolean).join(' / ')
# 只在该拼接之后 + ' (Build ...)'，原有版本描述/revision/分支一字不动。
# 纯显示改动，不碰网络/WoE/配置；匹配不到则安全跳过。
# ---------------------------------------------------------------------
echo "[diy-part2] 在固件版本末尾追加编译时间..."
STATUS_JS="feeds/luci/modules/luci-mod-status/htdocs/luci-static/resources/view/status/include/10_system.js"
BUILD_STAMP="$(TZ=Asia/Shanghai date '+%Y-%m-%d %H:%M') CST"
if [ -f "$STATUS_JS" ]; then
  STATUS_JS="$STATUS_JS" BUILD_STAMP="$BUILD_STAMP" python3 - <<'PY'
import os
p = os.environ["STATUS_JS"]
stamp = os.environ["BUILD_STAMP"]
with open(p, encoding="utf-8") as f:
    s = f.read()
needle = "[firmware, luciversion.branch].filter(Boolean).join(' / ')"
replacement = needle + " + ' (Build %s)'" % stamp
if needle in s:
    s = s.replace(needle, replacement, 1)
    with open(p, "w", encoding="utf-8") as f:
        f.write(s)
    print("[diy-part2] 固件版本末尾已追加 (Build %s)" % stamp)
else:
    print("[diy-part2] WARN: 10_system.js 渲染结构变化，跳过追加（不影响功能）")
PY
else
  echo "[diy-part2] WARN: 未找到 10_system.js，跳过追加（不影响功能）"
fi

# 设备选择"自愈"：若两种符号均未选中，主动写入新版符号兜底
if ! grep -qE 'CONFIG_TARGET_DEVICE_zte_zx279133_DEVICE_zte_f7615mv30=y|CONFIG_TARGET_zte_zx279133_DEVICE_zte_f7615mv30=y' .config; then
  echo "[diy-part2] 检测到设备未选中，写入新格式设备符号兜底"
  echo 'CONFIG_TARGET_DEVICE_zte_zx279133_DEVICE_zte_f7615mv30=y' >> .config
fi

# 应用 diy-part2 的改动，重新生成完整配置
make defconfig

# 最终校验
grep -E 'CONFIG_TARGET_DEVICE_zte_zx279133_DEVICE_zte_f7615mv30=y|CONFIG_TARGET_zte_zx279133_DEVICE_zte_f7615mv30=y' .config >/dev/null \
  || { echo "[diy-part2] 错误：设备 zte_f7615mv30 未被选中"; exit 1; }

echo "[diy-part2] 后处理完成，目标设备 zte_f7615mv30 已确认"
