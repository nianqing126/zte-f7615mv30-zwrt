# ZWRT · ZTE ZXHN F7615MV30 云编译固件仓库

基于 GitHub Actions 的在线云编译仓库，一键编译 [fxfall/ZWRT](https://github.com/fxfall/ZWRT) 针对 **中兴 ZXHN F7615MV30**（中国移动 Wi-Fi 6 光猫，vid=83）的固件。

> **为什么能编译**：上游 ZWRT 已于 2026-12-14 合入对 `F7615MV30` 的原生适配（PR #234，原 `next` 分支，现已并入 `master` 主线），设备标识 `zte_f7615mv30`，属于 `zte/zx279133` 平台，架构 `aarch64_cortex-a53`。本仓库只负责配置与云端自动化；构建时由 `diy-part1.sh` / `diy-part2.sh` 按需注入补丁与版本信息，不修改上游仓库本身。

## 设备与固件概况

| 项目 | 值 |
| --- | --- |
| 设备 | ZTE ZXHN F7615MV30 |
| 设备标识 | `zte_f7615mv30` |
| Target / Subtarget | `zte` / `zx279133` |
| 架构 | `aarch64_cortex-a53`（双核 Cortex-A53） |
| SoC / 内存 | ZX279133 / 512 MiB DDR |
| 闪存 | 256 MiB SPI-NAND |
| 网络 | 1× 2.5G (RTL8221B) + 3× 1G，XG-PON (GN28L97) |
| Wi-Fi | MT7916 DBDC Wi-Fi 6（原生 mac80211/mt76） |
| 内核 | Linux 7.3.x（ImmortalWrt 25.12 基线） |
| 产物 | `*-squashfs-sysupgrade.bin`、`*initramfs.itb` |

**已内置的功能 / 插件**（编译进固件，开箱即用）：

| 功能 | 包名 | 说明 |
| --- | --- | --- |
| Argon 主题 | `luci-theme-argon` | 已设为 LuCI 默认主题（含 argon-config 设置页） |
| UPnP | `luci-app-upnp` | 自动携带 `miniupnpd` 等依赖 |
| IPTV | `luci-app-zte-iptv` | ZWRT 专用：桥接 / Pure-fw4 OMCProxy / MSD Hub，含 `zte-iptv-omcproxy`、`zte-iptv-msd` |
| Mesh | `luci-app-zte-mesh` | ZWRT 专用，含 `zte-meshd` 守护进程 |
| FlowProxy | `luci-app-flowproxy` | ZWRT 流式转发（NPU 场景） |
| NPU 超频 | `luci-app-zte-oc` | ZX279133 NPU/CCI/NPPT 频率调节，LuCI「系统」菜单可调，含 20s 确认回滚保护 |

> 上游实机状态：`sysupgrade` 落盘冷启、MT7916 WOE、2.5G/1G、双 USB、`zwrt-ppu-selftest 9/9 PASS` 均已跑通，仅待带纤验证 O5 注册。

**版本号与时间备注**：每次编译的版本号、更新说明、时间戳会写入三处——① 固件内 `/etc/zwrt-buildinfo`（含版本/设备/分支/commit/时间/内置功能，可在路由器内 `cat` 查看）；② 产物包内 `编译信息.txt`；③ 自动发布的 Release（版本号作为 tag、更新说明作为正文）。

> **编译时间与 #297 修复**：管理页面「固件版本」中的 `(Build YYYY-MM-DD HH:MM CST)` 通过 `/etc/openwrt_release` 与 `/etc/os-release` 注入，与版本号使用同一北京时间。构建时默认保留 MT7916 WOE 0-CPU 硬件卸载、关闭会卡死上行的 ZX279133 硬件 BA Reorder（上游 issue #297 规避方案）；若上游补丁锚点发生变化，构建会报错中止。如需按上游原样编译，可在工作流中设置环境变量 `ZWRT_KEEP_HW_REORDER=1`。

## 快速开始

1. 点击本仓库右上角 **Fork**，复制到你自己的 GitHub 账号下。
2. 进入你 Fork 的仓库，打开 **Actions** 标签页，首次使用需启用工作流（首次运行会提示 "I understand my workflows, go ahead and enable them"）。
3. 在左侧选择工作流 **「云编译 ZWRT · F7615MV30 固件」**，点击 **Run workflow**，填写参数：
   - `branch`：选择源码分支，当前仅 `master`（原 `next` 已删除，其内容全部并入 `master` 主线，已包含 F7615MV30 适配）。
   - `version`：固件版本号。**留空则默认使用当前年月日时间**（如 `20261215-0810`）；也可自定义（如 `2026.12-稳定版`）。
   - `update_notes`：本次更新说明，可多行，会写入 Release 正文与包内说明文件。
4. 点击 **Run workflow** 启动编译。编译通常耗时约 30–90 分钟，取决于 GitHub Runner 负载与缓存命中情况。
   > 首次编译无缓存，耗时最长；后续编译可命中 ccache 与 `make download` 缓存而显著加快。
5. 编译完成后：
   - 在本次 Run 页面底部的 **Artifacts** 下载固件包（名称含版本号与 commit）；
   - 固件会**自动发布到 Releases**：tag 为 `v<版本号>-<commit>`，标题含版本号，正文含更新说明、源码信息与文件说明。

此外，工作流支持**定时编译**（每天北京时间 06:00 自动编译 `master`，版本号自动取当前时间）。**已取消推送触发**——仅修改并推送配置文件不会触发编译，需手动 Run workflow 或等待定时任务。

> 注：定时触发因无输入参数，版本号自动取当前年月日时间，更新说明显示为默认占位文本。

**关于 initramfs 固件**：每次编译**同时生成两种镜像**——`squashfs-sysupgrade.bin`（sysupgrade 落盘）与独立的 `initramfs.itb`（内存引导/救砖）。这依赖 `.config` 中的两项配置：`CONFIG_TARGET_ROOTFS_INITRAMFS=y` 与 `CONFIG_TARGET_ROOTFS_INITRAMFS_SEPARATE=y`（ZWRT 的 PON ONU 走独立 initramfs 机制，只开第一项会把 initramfs 嵌入 sysupgrade 而不产出独立 `.itb`）。工作流在打包时会强校验两种镜像都存在，缺任一即报错终止。

## 仓库结构

```
.
├── .github/workflows/build.yml   # 云编译工作流（核心）
├── .config                       # defconfig 种子配置（设备/特性选择）
├── diy-part1.sh                  # 预处理脚本：feeds 后、defconfig 前
├── diy-part2.sh                  # 后处理脚本：defconfig 后、编译前
├── .gitignore
└── README.md
```

## 自定义编译

- **增删软件包 / 改特性**：编辑 `.config`（defconfig 语法）。想加插件时，在 `diy-part2.sh` 中按 `CONFIG_PACKAGE_xxx=y` 追加，脚本末尾会自动 `make defconfig`。
- **换源码分支或地址**：修改 `build.yml` 顶部的 `env.REPO_URL`，或在手动触发时选择 `branch`。
- **换设备**：把 `.config` 中的设备符号、`build.yml` 里的 `DEVICE_NAME`、`TARGET_DIR` 与产物匹配规则一起改成目标机型即可。
- **调整定时策略**：编辑 `build.yml` 中的 `on.schedule` cron（UTC 时区）。

## 刷机注意事项（重要）

固件来自上游真实适配，分区规划为 `nand-ubi` 布局，务必注意：

1. **保留原厂只读分区**：前 23 MiB 的 `u-boot / others / parameter tags / wlan / usercfg / middle` 为原厂校准/引导分区，ZWRT 落盘时对其**只读保留**，切勿擦写（尤其 `wlan` 分区存放 Wi-Fi 校准数据）。刷机前建议通过 TTL / `dd` 完整备份原厂固件。
2. **两种镜像的用途**：
   - `initramfs.itb`：内存引导镜像，用于首次验证刷机、救砖，不写入闪存。
   - `squashfs-sysupgrade.bin`： sysupgrade 落盘固件，验证通过后用于正式升级。
3. **首刷流程建议**：先用 `initramfs.itb` 内存启动验证硬件（网口、Wi-Fi、PON），确认无误后再 `sysupgrade` 写入 `squashfs-sysupgrade.bin`。
4. **切换到新分区布局后需改 U-Boot 启动命令**：原厂 `zxboot` 只接受 `0x99999999` 封装的 FIT。写入 ZWRT 的 `nand-ubi` 布局（kernel @ `0x1700000`、UBI @ `0x2700000`）后，须将 U-Boot 环境变量改为：
   ```
   mtd read kernel 0x88000000; bootm 0x88000000#config-1
   ```
   否则设备会重启进入被清空的原厂槽位。
5. **风险提示**：刷机有变砖风险，请具备 TTL 串口救援能力后再操作，并严格遵循上游 [docs/README.md](https://github.com/fxfall/ZWRT/blob/master/docs/README.md) 中的机型刷机教程与分区红线。

## 致谢与许可

- 固件源码：[fxfall/ZWRT](https://github.com/fxfall/ZWRT)（基于 OpenWrt / ImmortalWrt，GPL-2.0-only）。
- F7615MV30 适配贡献者：deepsleepv4（PR #234）。
- 本仓库仅提供自动化编译配置，固件版权与许可遵循上游各项目。
