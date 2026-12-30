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
# 将默认 LAN 地址改为 192.168.15.1/24（上游 config_generate 默认 192.168.1.1）。
# 首次启动时 OpenWrt 的 config_generate 先生成 network.lan（static），
# 本脚本用 99-zz- 前缀排在其后执行，覆盖 LAN IP 并确保 DHCPv4 开启。
# 只作用于本机型固件，不依赖 board_name 判断。
# ---------------------------------------------------------------------
cat > package/base-files/files/etc/uci-defaults/99-zz-f7615mv30-network <<'EOF'
#!/bin/sh
[ "$(uci -q get network.lan.proto)" = "static" ] || exit 0
uci -q set network.lan.ipaddr='192.168.15.1'
uci -q set network.lan.netmask='255.255.255.0'
uci -q set dhcp.lan.dhcpv4='server'
uci -q delete dhcp.lan.ignore
uci -q commit network
uci -q commit dhcp
exit 0
EOF
chmod +x package/base-files/files/etc/uci-defaults/99-zz-f7615mv30-network
echo "[diy-part2] 已设置默认 LAN 地址为 192.168.15.1/24"

# ---------------------------------------------------------------------
# 写入固件编译时间戳到 /etc/zwrt-buildinfo（打包备注时间，可在路由器内查看）
# ---------------------------------------------------------------------
BUILD_TIME="$(TZ=Asia/Shanghai date '+%Y-%m-%d %H:%M:%S %Z')"
FW_VERSION="${FW_VERSION:-$(TZ=Asia/Shanghai date '+%Y%m%d-%H%M')}"
SRC_COMMIT="${SRC_COMMIT:-unknown}"
SRC_BRANCH_ACTUAL="${SRC_BRANCH_ACTUAL:-master}"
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
Built-in    : argon theme, UPnP, IPTV(zte), Mesh(zte), FlowProxy, NPU OC(zte-oc)
EOF
echo "[diy-part2] 已写入版本号 ${FW_VERSION} 与编译时间戳: ${BUILD_TIME}"

# ---------------------------------------------------------------------
# 在 LuCI「状态 -> 固件版本」原有数据末尾追加编译日期时间（北京时间）
# 渲染在 luci-mod-status 的 10_system.js：
#   [firmware, luciversion.branch].filter(Boolean).join(' / ')
# 只在该拼接之后 + ' (Build ...)'，原有版本描述/revision/分支一字不动。
# 纯显示改动，不碰网络/WoE/配置；匹配不到则安全跳过。
# ---------------------------------------------------------------------
# ---------------------------------------------------------------------
# 将编译日期时间写入 release 元数据（页面显示），派生于同一个 FW_VERSION
# 使「固件版本描述」与固件文件名/Release 版本号的时间完全一致。
# LuCI 状态页的固件版本读取 boardinfo.release.description，即 /etc/openwrt_release
# 的 DISTRIB_DESCRIPTION；不用改静态 JS，也避免浏览器缓存旧 10_system.js。
# ---------------------------------------------------------------------
BUILD_STAMP="$(TZ=Asia/Shanghai date '+%Y-%m-%d %H:%M') CST"
if [[ "${FW_VERSION:-}" =~ ^v?([0-9]{4})([0-9]{2})([0-9]{2})-([0-9]{2})([0-9]{2})$ ]]; then
    BUILD_STAMP="${BASH_REMATCH[1]}-${BASH_REMATCH[2]}-${BASH_REMATCH[3]} ${BASH_REMATCH[4]}:${BASH_REMATCH[5]} CST"
fi
BUILD_LABEL="Build ${BUILD_STAMP}"
RELEASE_T="package/base-files/files/etc/openwrt_release"
if [ -f "$RELEASE_T" ]; then
    if grep -q '(Build ' "$RELEASE_T"; then
        echo "[diy-part2] release description 已包含 Build 标记，跳过"
    else
        sed -i "s|^\(DISTRIB_DESCRIPTION='.*\)'\$|\1 (${BUILD_LABEL})'|" "$RELEASE_T"
        echo "[diy-part2] 已写入 release description: ${BUILD_LABEL}"
    fi
else
    echo "[diy-part2] WARN: 未找到 $RELEASE_T，跳过版本描述注入"
fi
OSREL_T="package/base-files/files/usr/lib/os-release"
if [ -f "$OSREL_T" ]; then
    if grep -q '(Build ' "$OSREL_T"; then
        echo "[diy-part2] os-release 已包含 Build 标记，跳过"
    else
        sed -i "s|^\(OPENWRT_RELEASE=.*\)\"\$|\1 (${BUILD_LABEL})\"|" "$OSREL_T"
        echo "[diy-part2] 已写入 os-release: ${BUILD_LABEL}"
    fi
else
    echo "[diy-part2] WARN: 未找到 $OSREL_T，跳过 os-release 注入"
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
