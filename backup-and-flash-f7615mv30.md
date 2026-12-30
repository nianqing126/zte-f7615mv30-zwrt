# ZTE ZXHN F7615MV30 完整备份与刷机流程（含原厂回退）

- **适用机型**：ZTE ZXHN F7615MV30（中国移动，HW V3.0，`vid=83`）— 已实测
- **刷机性质**：**替换式**（ZWRT 与原厂系统不共存，落盘后原厂系统不再启动）
- **核心原则**：**先备份、后刷机；备份不完整，不许断电、不许写 Flash**
- **配套文档**：刷机操作步骤见 [ttl-flash-f7615mv30.md](ttl-flash-f7615mv30.md)，本文聚焦"备份"与"回退"的完整细节

> 本机型为 **Secure Boot（133s）** 机型，一旦丢失 `parameter tags`（LOID/校准）或 `wlan`（Wi-Fi EEPROM），普通手段无法恢复。本文提供两级备份策略：**A. 关键校准区最小备份**（必做）与 **B. 全片完整镜像备份**（强烈建议）。

---

## 〇、为什么必须"在刷机前"备份

这是本机型最容易踩的坑：

- **原厂有 14 个 MTD 分区**，`kernel1`/`kernel2`/`osgi1`/`osgi2`/`plugin_data`/`rootfs1`/`rootfs2` 一应俱全。
- **ZWRT 启动后只认 8 个分区**：前 6 个只读区保留，后面变成 `kernel`(16 MiB) + `ubi`(217 MiB)。原厂的 `kernel1/kernel2/rootfs*` 视图**不复存在**。
- 因此 **进入 ZWRT 内存版之后再想备份原厂系统，已经来不及**——原厂 `kernel1/kernel2/rootfs` 的区域已被 `ubi` 覆盖规划。

结论：**完整原厂备份只能在「原厂系统 / 原厂 U-Boot」阶段完成**，即本文第一、二步。

---

## 一、原厂分区表（备份的对象）

来自上游 PR #234 的实机 `cat /proc/mtd`（已脱敏），11 个有效分区正好铺满 256 MiB：

| MTD | 分区名 | 起始偏移 | 大小 | 备份优先级 | 内容 / 说明 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `mtd0` | `whole flash` | `0x00000000` | `256 MiB` | 见下方全片备份 | 全片视图（非独立物理分区） |
| `mtd1` | `u-boot` | `0x00000000` | `3 MiB` | 🔴 必备份 | 引导链 + U-Boot 环境变量区 |
| `mtd2` | `others` | `0x00300000` | `2 MiB` | 🔴 必备份 | boot image id、启动相关 |
| `mtd3` | `parameter tags` | `0x00500000` | `2 MiB` | 🔴 **最高** | **MAC / SN / LOID / GN28L97 光模块校准**——丢失无法自助恢复 |
| `mtd4` | `wlan` | `0x00700000` | `2 MiB` | 🔴 **最高** | **MT7916 4K EEPROM + 真实 Wi-Fi MAC** |
| `mtd5` | `usercfg` | `0x00900000` | `8 MiB` | 🔴 必备份 | 用户配置 + 备份校准 |
| `mtd6` | `middle` | `0x01100000` | `6 MiB` | 🟠 建议 | 原厂中间件 |
| `mtd7` | `kernel1` | `0x01700000` | `40 MiB` | 🟠 建议 | 原厂内核槽 A（`zxboot` 候选） |
| `mtd8` | `kernel2` | `0x03f00000` | `40 MiB` | 🟠 建议 | 原厂内核槽 B（`zxboot` 候选） |
| `mtd9` | `osgi1` | `0x06700000` | `50 MiB` | ⚪ 可选 | 运营商业务数据 |
| `mtd10` | `osgi2` | `0x09900000` | `50 MiB` | ⚪ 可选 | 运营商业务数据 |
| `mtd11` | `plugin_data` | `0x0cb00000` | `53 MiB` | ⚪ 可选 | 插件数据（ZWRT 会把 `ubi` 建在这一带） |

> 前 6 个分区（`mtd1`..`mtd6`，共 23 MiB）是 ZWRT **只读保留**的校准/引导区，刷机不会覆盖它们；但**备份它们仍是铁律**——这是回退和救砖的底气，也是唯一存放 LOID 与 Wi-Fi 校准的地方。

---

## 二、备份方式总览（按需选择）

| 方式 | 适用场景 | 需要条件 | 产出 |
| :--- | :--- | :--- | :--- |
| **A. 分区级备份**（推荐必做） | 备份 6 个关键只读区 + 可选 kernel/rootfs | 内存版 ZWRT 或原厂 shell + `dd`/`nanddump` | 每个分区一个 `.bin` |
| **B. 全片镜像备份**（最保险） | 完整保存整片 256 MiB，可整片回退 | U-Boot + TFTP，或内存版 + `dd` | 一个 `fullflash.bin` |
| **C. 免拆机备份**（原厂 shell 可用时） | 原厂系统能 SSH/串口进 shell | 原厂 account 或 UART 登录 | 分区或全片 |

> 硬盘空间提示：全片镜像 256 MiB；分区级关键备份（前 6 区）约 23 MiB。请确保电脑有足够空间。

---

## 三、方式 A：分区级备份（关键区，必做）

### A1. 在 ZWRT 内存版中备份（推荐，无需原厂账号）

先用 [刷机教程](ttl-flash-f7615mv30.md) 的第 1、2 步，通过 TTL + TFTP 把 `initramfs.itb` 启动到内存版（此时**尚未写 Flash**），然后：

```bash
# 1. 先看分区，确认 6 个只读区（mtd0..mtd5）与 kernel/ubi（mtd6/mtd7）
cat /proc/mtd

# 2. 逐个备份关键只读分区到 /tmp（内存盘，注意别塞满；总约 23 MiB）
mkdir -p /tmp/factory-backup
for i in 0 1 2 3 4 5; do
  dd if=/dev/mtd$i of=/tmp/factory-backup/mtd$i.bin bs=64k
done

# 3. 校验：记录每个文件的 SHA256，日后比对
cd /tmp/factory-backup && sha256sum mtd*.bin > sha256sums.txt && cat sha256sums.txt
```

把 `/tmp/factory-backup/` 整个目录用 `scp` 拷到电脑安全保存：

```bash
# 电脑上执行（内存版 root 默认无密码）
scp -O -r root@192.168.15.1:/tmp/factory-backup ./f7615mv30-factory-backup
```

> `/dev/mtdN` 是字符设备（按擦除块读）；也可用 `/dev/mtdblockN`（块设备）。带 `read-only` 标记的原厂区在 ZWRT 里仍可读，不会被挂载改写。

### A2. 在原厂系统 shell 中备份（若可登录原厂）

原厂 14 分区都可见，可一次备份全部关键分区（含 `kernel1/kernel2/rootfs`）：

```bash
mkdir -p /tmp/factory-backup
# 备份前 6 个只读区（编号以原厂 /proc/mtd 为准，whole flash 是 mtd0）
for i in 1 2 3 4 5 6; do
  dd if=/dev/mtd$i of=/tmp/factory-backup/stock_mtd$i.bin bs=64k
done
# 可选：备份原厂 kernel 与 rootfs，以便日后整机回退
for i in 7 8 12 13; do
  dd if=/dev/mtd$i of=/tmp/factory-backup/stock_mtd$i.bin bs=64k
done
sha256sum /tmp/factory-backup/*.bin > /tmp/factory-backup/sha256sums.txt
```

再把目录 `scp` 到电脑。原厂 shell 的开启方式因固件版本而异（多为串口登录或开启 SSH），若无法登录请改用 A1。

---

## 四、方式 B：全片完整镜像备份（最保险）

整片备份的好处是**可整机级回退**，不依赖对分区布局的理解。提供两种做法。

### B1. U-Boot 下用 TFTP 上传整片（不依赖任何系统）

思路：在 U-Boot 里把 Flash 内容读进内存，再用 `tftp` 传到电脑。256 MiB 内存放得下（512 MiB DDR），但注意避开高端保留区。

```text
# 电脑上先启动 TFTP 服务端，根目录可写，放行 UDP 69
# 串口进入 U-Boot（=>）后：
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.100
ping 192.168.1.100

# 把整片 256 MiB 读到内存 0x88000000 起（低端 256MiB，避开 0x9xx 保留区）
sf probe 0
sf read 0x88000000 0x0 0x10000000

# 上传到电脑，保存为 fullflash.bin（不同 U-Boot 上传命令不同，二选一）
tftpput 0x88000000 0x10000000 fullflash.bin
# 若上面命令不存在，用: tftp 0x88000000 fullflash.bin 0x10000000  (部分机型语法)
```

> ⚠️ 若 `sf probe/read` 不被支持，或 TFTP 传输 256 MiB 不稳定，请改用 B2。上传耗时较长，务必保证串口稳定、不断电。

### B2. 内存版 ZWRT 下整片备份（更简单可靠）

在内存版 ZWRT 中：

```bash
# 整片读取（mtd0 在 ZWRT 下是 u-boot 分区；整片用 /dev/mtdblock0? 需注意）
# 更稳妥：直接 dd 整片字符设备（若内核暴露整片 mtd）
dd if=/dev/mtd0 of=/tmp/fullflash.bin bs=128k
# 说明：若 /dev/mtd0 在 ZWRT 下仅为 u-boot(3MiB)，则整片备份请用 A2（原厂 shell）
sha256sum /tmp/fullflash.bin
scp -O root@192.168.15.1:/tmp/fullflash.bin ./fullflash.bin
```

> ZWRT 内存版把 `mtd0` 定义为 `u-boot`(3 MiB)，并非整片视图。因此**在 ZWRT 下做全片备份不可靠**，全片备份请以 **B1（U-Boot `sf read`）** 或 **A2（原厂 shell，能读到 `whole flash` mtd0）** 为准。若两者都不可行，则至少完成方式 A 的关键区备份，可满足绝大多数救砖与回退需求。

---

## 五、备份完整性校验（回退前的最后一道关）

在电脑上对收到的备份做校验并妥善存档：

```bash
cd ./f7615mv30-factory-backup
# 比对 SHA256（与设备端 sha256sums.txt 逐条核对）
sha256sum -c sha256sums.txt
# 检查文件大小是否合理（关键 6 区合计约 23 MiB）
ls -lh
# 建议：把备份压缩加密后异地保存一份，防止本地磁盘故障
tar czf f7615mv30-backup-$(date +%Y%m%d).tar.gz .
```

**至少应确认 `mtd3 (parameter tags)`、`mtd4 (wlan)` 两个文件的大小分别为 `2097152` 字节（2 MiB）且可被 `xxd` 打开**，这是回退时最救命的两个分区。

---

## 六、备份完成后的刷机流程（摘要）

备份校验无误后，按 [ttl-flash-f7615mv30.md](ttl-flash-f7615mv30.md) 完整流程操作，关键节点如下（参数为本机型专有，勿照搬其它机型）：

1. **中断进 U-Boot**，先 `printenv` + `mtd list` 留档（原厂 14 分区）。
2. **TFTP 启动内存版**：
   ```text
   setenv ipaddr 192.168.1.1
   setenv serverip 192.168.1.100
   tftpboot 0x88000000 immortalwrt-zte-zx279133-zte_f7615mv30-initramfs.itb
   bootm 0x88000000#config-1
   ```
3. **内存版中刷正式固件**（确认 `ubi` 为 `mtd7`）：
   ```bash
   ubidetach -m 7 2>/dev/null || true
   ubiformat /dev/mtd7 -y
   sysupgrade -n /tmp/immortalwrt-zte-zx279133-zte_f7615mv30-squashfs-sysupgrade.bin
   ```
4. **重启瞬间再进 U-Boot**，设置并保存本机型的 `mtdparts` 与 `bootcmd`：
   ```text
   setenv mtdparts 'mtdparts=spi-nand0:256m@0x0(whole flash),3m@0x0(u-boot),2m@0x300000(others),2m@0x500000(parameter tags),2m@0x700000(wlan),8m@0x900000(usercfg),6m@0x1100000(middle),16m@0x1700000(kernel),217m@0x2700000(ubi)'
   setenv bootcmd 'mtd read kernel 0x88000000; bootm 0x88000000#config-1'
   mtd list
   saveenv
   reset
   ```
   > 注意：本机型 `ubi` 是 217 MiB、**无 `bbt_reserved`**，勿套用 F7615UV3b 的 216 MiB + bbt 写法。

---

## 七、回退原厂（用备份救回）

ZWRT 覆盖了原厂 `kernel1/kernel2/rootfs` 空间，**不能**直接 `zxboot` 切回原厂。按备份程度选择回退方式：

### 7.1 仅备份了关键区（方式 A）——局部恢复

多数情况只是想恢复"原厂可启动"，用 U-Boot TFTP 把备份的分区写回：

```text
# 以恢复 u-boot(mtd1)、parameter tags(mtd3)、wlan(mtd4) 为例
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.100
tftpboot 0x88000000 stock_mtd3.bin
nand erase 0x500000 0x200000
nand write 0x88000000 0x500000 0x200000
# 其余分区同理，偏移/大小见第一节分区表
# 全部写回后恢复原厂启动命令：
setenv bootcmd zxboot
saveenv
reset
```

> 仅恢复前 6 个只读区**不足以**让原厂系统启动——因为 `kernel1/kernel2/rootfs` 已被 ZWRT 覆盖。局部恢复适用于"修回校准数据但继续用 ZWRT"或配合完整 kernel/rootfs 备份一起恢复。

### 7.2 有全片镜像（方式 B）——整机级回退（最彻底）

把保存的 `fullflash.bin` 整片写回，等同出厂状态：

```text
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.100
tftpboot 0x88000000 fullflash.bin
sf probe 0
sf erase 0x0 0x10000000
sf write 0x88000000 0x0 0x10000000
setenv bootcmd zxboot
saveenv
reset
```

或在能进原厂/内存版 shell 时用 `dd`：

```bash
dd if=/tmp/fullflash.bin of=/dev/mtdblock0 bs=128k
```

> 全片写回耗时较长（256 MiB），全程**严禁断电**。写回后 `bootcmd` 恢复为 `zxboot`，即回到原厂系统。

---

## 八、刷机/回退Checklist（打印核对）

**刷机前**
- [ ] 已备份 `mtd3 parameter tags` 与 `mtd4 wlan`（最高优先级），校验通过
- [ ] 已备份前 6 个只读区（方式 A），`sha256sum -c` 通过
- [ ] （可选）已做全片备份（方式 B）
- [ ] 备份文件已异地保存一份
- [ ] 备好 3.3V USB-TTL，仅接 TX/RX/GND
- [ ] 电脑静态 IP `192.168.1.100/24`，TFTP 放行 UDP 69

**刷机中**
- [ ] 原厂 `printenv`/`mtd list` 已留档
- [ ] 内存版用 `bootm 0x88000000#config-1` 启动（非裸 `bootm`）
- [ ] `ubi` 确认为 `mtd7` 后再 `ubiformat`
- [ ] `mtdparts`/`bootcmd` 用本机型 217 MiB / 无 bbt 参数，`saveenv` 后 `printenv` 复核

**回退时**
- [ ] 明确目标是"局部恢复校准"还是"整机回退"，选对 7.1 / 7.2
- [ ] 全片写回全程供电稳定
- [ ] `bootcmd` 已恢复 `zxboot` 并 `saveenv`

---

## 九、风险提示

- **Secure Boot 机型**：`parameter tags`、`wlan` 一旦丢失且无备份，基本无法自助恢复，只能返厂或找专用校准工具。
- **不要跨机型套用偏移**：F7615MV30 的 `kernel@0x1700000`、`ubi@0x2700000`(217 MiB, `mtd7`)、前 23 MiB 六只读区、无 `bbt_reserved` 均为本机型专有。
- **备份不是可选项**：本文所有回退路径都依赖事先备份。没有备份 = 没有回头路。
- 刷机与回退均有变砖风险，操作前请确保已完整阅读 [刷机教程](ttl-flash-f7615mv30.md) 与上游 [docs/README.md](https://github.com/fxfall/ZWRT/blob/master/docs/README.md)。

> 固件与适配遵循上游 [fxfall/ZWRT](https://github.com/fxfall/ZWRT)（GPL-2.0-only）。原厂分区表数据来源：PR #234 实机采集（已脱敏）。
