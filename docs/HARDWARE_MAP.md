# TB-J716F 真机硬件事实表（Single Source of Truth）

> 采集时间：2026-12-26  
> 采集设备：Lenovo Xiaoxin Pad Pro 2021 (`Lenovo TB-J716F`)  
> 采集方式：ADB + Magisk Root **100% 只读采集**，原始转储位于 `device-dump/`（不入 Git）。

---

## 1. 平台与引导基础

| 项目 | 实机验证值 | 来源 |
| :--- | :--- | :--- |
| 机型 / 代号 | `Lenovo TB-J716F` / `J716F` (`lenovo,j716f`) | `getprop` |
| SoC 平台 | Qualcomm Snapdragon 870 (`kona` / `qcom,sm8250`) | `getprop` / `cmdline` |
| 内存 | **6 GB** (`MemTotal: 5804904 kB`) | `/proc/meminfo` |
| 基带 | `apq`（纯 Wi-Fi 版，无蜂窝基带） | `cmdline` |
| 当前运行内核 | `4.19.157-perf+ #1 SMP PREEMPT Mon Feb 5 02:14:14 CST 2024 aarch64` | `uname -a` |
| Bootloader 状态 | **已解锁**（`androidboot.vbmeta.device_state=unlocked`, `verifiedbootstate=orange`）；**⚠️ 实测 ABL 移除了 `fastboot boot` 命令（返回 `FAILED (remote: 'unknown command')`）** | `/proc/cmdline` / `fastboot` 实测 |
| 分区方案 | **A/B 动态分区**，当前活动槽位 `_a`（`slot-successful:a=yes, retry=6`；`slot-successful:b=no, unbootable=no, retry=0`） | `cmdline` / `fastboot getvar all` |
| DTB / DTBO 索引 | `androidboot.dtb_idx=0`, `androidboot.dtbo_idx=1` | `/proc/cmdline` |
| 实时设备树大小 | `live_fdt.dtb` = 711,130 bytes (Magic `D0 0D FE ED`) | `/sys/firmware/fdt` |
| 串口 / Earlycon | `ttyMSM0,115200n8`, `earlycon=msm_geni_serial,0xa90000` | `/proc/cmdline` |

### `boot_a` 精确 Android Boot Image Header 参数

来自实机 `/dev/block/bootdevice/by-name/boot_a`（`sde11`，分区大小 `98304 KiB` = **96 MiB**）：

```text
magic          = ANDROID!
header_version = 2
page_size      = 4096
header_size    = 1660
kernel_format  = uncompressed ARM64 Image (offset +0x38 magic = "ARMd")
kernel_addr    = 0x00008000  (kernel_size = 39528464)
ramdisk_addr   = 0x01000000  (ramdisk_size = 1316654)
second_addr    = 0x00000000  (second_size = 0)
tags_addr      = 0x00000100
dtb_addr       = 0x01f00000  (dtb_size = 1597734)
os_version     = 11.0.0      (raw = 0x1600017c)
os_patch_level = 2023-12
```

**ABL 设备树匹配 ID**（来自 `live_fdt.dts` 根节点，主线 DTS 必须原样保留）：
- `qcom,msm-id = <0x164 0x20001>;`（`QCOM_ID_SM8250` v2.1）
- `qcom,board-id = <0x2010008 0x0>;`
- 物理按键：`pon_pwrkey`（Power）、`pon_resin`（Volume Down）、`gpio-keys` `PM8150 GPIO 6` active-low（Volume Up，`power-source = <1>`, `bias-pull-up`）。

> **注意**：打包主线 Linux `boot-test.img` 时，必须使用上述精确的 `header_version=2`、`pagesize=4096`、`base=0x00000000`、未压缩 ARM64 `Image` 及对应 offset，同时保留 `os_version=11.0.0` 和 `os_patch_level=2023-12` 以防 ABL 拒绝引导。

---

## 2. 存储与关键分区布局

### 内置 UFS（`1d84000.ufshc`，6 个 LUN：`sda`–`sdf`）

| 分区名 | 块设备 | 大小 / 文件系统 | 用途与安全规则 |
| :--- | :--- | :--- | :--- |
| `boot_a` / `boot_b` | `/dev/block/sde11` / `sde34` | 96 MiB | **`boot_a` 永不触碰；仅经 `fastbootd` 刷写隔离副槽 `boot_b`** |
| `dtbo_a` / `dtbo_b` | `/dev/block/sde17` / `sde40` | 24 MiB | 只读参考 |
| `vbmeta_a` / `vbmeta_b` | `/dev/block/sde16` / `sde39` | 64 KiB | 勿随意改动 |
| `modem_a` / `modem_b` | `/dev/block/sde4` / `sde27` | ~395 MiB (vfat) | 含 ADSP/CDSP/SLPI/Venus/QCA6390 签名固件 |
| `bluetooth_a` | `/dev/block/sde5` | vfat | 含 QCA6390 蓝牙固件（`htbtfw20.tlv` 等） |
| `dsp_a` | `/dev/block/sde9` | 64 MiB (ext4) | 含 DSP 动态库 |
| `persist` | `/dev/block/sda2` | ext4 | **严禁写入**（原厂备份在旧仓库） |
| `fpinfo` | `/dev/block/sda6` | 1 MiB | **严禁写入**（含 SN/指纹信息） |
| `super` | `/dev/block/sda17` | 动态分区 | Android system/vendor/product |
| `userdata` | `/dev/block/sda18` | f2fs (加密) | Android 用户数据，前期不碰 |

### 外置 microSD 卡槽（`8804000.sdhci` / 主线 `&sdhc_2`）

- 设备节点：`/dev/block/mmcblk0`（型号 `ED2S5`，三星 128 GB，总扇区 `250347520` ≈ 119.4 GiB，UHS SDR104）。
- **✅ 已完成 `live_fdt.dts` 核验与 BayHubTech BH201 上电逻辑确认**：
  - 原厂内核启用了 **`CONFIG_MMC_SDHCI_BH201=y`**，说明主板 TF 卡槽路径上串接了 **BayHubTech BH201** SD 3.0 UHS-I 信号调理/桥接芯片（`dmesg` 日志：`apply bht power on patch`、`Load BHT patch RC8.3.1-DS=3a`、`BHT MSG:enter bht tuning`）。
  - 精确供电与 GPIO（均已与 `dmesg` 实测编号核对，原厂 TLMM base = `1100`）：
    - `vmmc-supply` (`vdd`)：`PM8150L L9` (`vreg_l9c_2p9`, `2.704–2.960 V`, 目标 `2.95–2.96 V`, `qcom,vdd-always-on`)
    - `vqmmc-supply` (`vdd-io`)：`PM8150L L6` (`vreg_l6c_2p9`, `1.800–2.960 V`)
    - `cd-gpios`：`TLMM GPIO 77` (`0x4d`, `GPIO_ACTIVE_HIGH`，对应 `dmesg` 的 `detect_gpio pin 1177`，插卡状态为 `1`，`storage_cd` 内部上拉)
    - **`pwr-gpios`（BH201 / 卡槽供电使能）**：`TLMM GPIO 116` (`0x74`, `GPIO_ACTIVE_HIGH`，对应 `dmesg` 的 `pwr_gpio pin 1216`，上电拉高为 `1`)
    - `pinctrl`：`sdc2_clk/cmd/data` 工作态 `drive-strength = <16>`（睡眠态 `2`），`clk` 无上下拉，`cmd/data` 上拉。
  - **✅ P1 主线实机验证结论（2026-12-26）**：
    - 在 `dts/sm8250-lenovo-j716f.dts` 中将 `TLMM GPIO 116` 建模为串联在 `vreg_l9c_2p9`（下限抬升至 `2.960 V`）上的 `regulator-fixed`（`vreg_sdcard_bh201`, `startup-delay-us = <10000>`），配齐原厂 `16 mA` 引脚驱动强度后，主线 `sdhci-msm` **无需任何树外 BH201 驱动补丁**即一次打通完整 **UHS-I SDR104（`201,999,975 Hz`, 4-bit, `1.80 V`, ADMA 64-bit）**。
    - 实测性能与稳定性：原始只读 `78.3 MB/s`，`hdparm -t` 缓冲读 `67.02 MB/s`，256 MiB 持续写入+`fsync` `34.5 MB/s`，清缓存冷读+SHA-256 `58.5 MB/s`（100% 校验一致），整个 ext4 部署与 256 MiB 写入期间 `dmesg` **零 MMC/CRC/超时错误**。
    - **⚠️ BH201 `mmc_erase` (`CMD32/33/38`) 特性记录**：仅在 `mkfs.ext4` 发送整盘 `BLKDISCARD` 时观测到 `mmc_erase: group start/end error -84`（`mke2fs` 自动回退不影响建盘与数据完整性）；日常使用切勿为 `/dev/mmcblk0p2` 启用 `discard` 挂载参数或 `fstrim.timer`（`/etc/fstab` 已使用 `defaults,noatime,errors=remount-ro`）。
- **✅ 当前状态（P1 已部署）**：外置三星 128 GB TF 卡已按双分区 GPT 部署：**`p1 = 16 GiB FAT32 (SHARED)`**（跨 Android / Windows / Ubuntu 共享）+ **`p2 = 103.4 GiB ext4 (LABEL=ubuntu-root)`**（Ubuntu 24.04.5 LTS ARM64 根文件系统）。

---

## 3. 已验证硬件器件清单（实机 I2C / Input / Firmware）

| 子系统 | 芯片 / 器件型号 | 总线 / 地址 / 节点 | 实机配套固件位置 | 主线 Linux 驱动现状 |
| :--- | :--- | :--- | :--- | :--- |
| **显示面板** | **EDO AMOLED `rm692e6_edo_amoled_cmd`**（2560×1600@90Hz 双 DSI 命令模式） | `msm_drm.dsi_display0` | 无额外固件 | ✅ **P2 已完全打通**：`panel-raydium-rm69380` 扩展 `raydium,rm692e6`（`patches/0001`）+ SM8250 双 DSI CMD/DPU 修复（`patches/0002`）+ `refgen@88e7000` + `dpu_use_virtual_planes=1` |
| **GPU** | Qualcomm Adreno 650 | SoC 内置 | 上游 `a650_sqe.fw` (v274) + `a650_gmu.bin` + 原机签名 `a650_zap.mbn` | ✅ **P2 已完全打通**：`drm/msm` + Mesa 25.2.8 Freedreno (GL 4.6 / ES 3.2) + Turnip (Vulkan 1.3.318) |
| **主触控 + 手写笔** | Goodix `gt738x`（GT7385P/7386，兼有 `fts` 备用节点） | `i2c-7 @ 0x5d`（主线 `&i2c13` 100 kHz） | `/lib/firmware/goodix/j716f_cfg.bin`（切片自 `goodix_cfg_group.bin`） | ✅ **P3 已打通**：`goodix.c` + `patches/0005`（16-bit 寄存器 + `0x824E` 报告块 + 12-bit MPP 手写笔） |
| **原装键盘 / 触控板** | Lenovo HID 键盘 (`17EF:610B`) + Elan TouchPad (`04F3:3164`) | `i2c-2 @ 0x61` (`&i2c4`), `i2c-5 @ 0x60` (`&i2c1`) | 无 | ✅ **P3 已打通**：`i2c-hid-of` + `hid-multitouch` + `patches/0005..0006` |
| **Wi-Fi 6** | **Qualcomm QCA6390** | PCIe0 (`17cb:1101`) | `/lib/firmware/ath11k/QCA6390/hw2.0/` (`amss.bin`, `m3.bin`, `board-2.bin`, `board.bin`) | ✅ **P3 已打通**：`ath11k_pci` + `pwrseq-qcom-wcn` + `patches/0003` |
| **蓝牙 5.2** | **Qualcomm QCA6390 (Hastings)** | GENI UART (`&uart6` @ `0x998000`) | `/lib/firmware/qca/htbtfw20.tlv`, `htnv20.bin` | ✅ **P3 已打通**：`hci_qca` + `patches/0004` + `local-bd-address` |
| **扬声器功放** | 4× **Cirrus Logic CS35L41** (Rev B2) | `i2c-2 @ 0x40, 0x41, 0x42, 0x43` (`&i2c4`) | `/lib/firmware/cirrus/cs35l41-dsp1-spk-prot-j716f-{1..4}.{wmfw,bin}`（独立映射 `prot1..4.bin`） | ✅ **P4/P5 已打通**：`snd-soc-cs35l41-i2c` + `qdsp6` + `patches/0007..0008` + ALSA UCM2 + PipeWire 1.0.5 + 独立四声道声学调音 |
| **麦克风 ADC & DMIC** | LPASS VA/TX 双路 MEMS DMIC + Everest `es7210` 4-ch ADC | LPASS LPI DMIC + `i2c-4 @ 0x40` (`&i2c15`) | 无 | ✅ **P4 已打通**：`snd-soc-lpass-{va,tx}-macro` + `snd-soc-es7210` + PipeWire 默认双声道录音 |
| **音频 / 传感器 DSP** | Qualcomm ADSP + SLPI（CDSP 保持禁用） | remoteproc (`17300000`, `5c00000`) | `/lib/firmware/qcom/sm8250/lenovo/j716f/{adsp,slpi}.mbn` | ✅ **P4 已打通**：`qcom_q6v5_pas` + 内核内置 `qcom_pd_mapper` |
| **电池与充电** | TI `bq27541` 电量计 + PM8150B TCPM（SMB1390/HL6111R 硬件自主快充） | `i2c-6 @ 0x55` (`&i2c3`), PM8150B SPMI | 无 | ✅ **P4 已打通**：`bq27xxx_battery_i2c` + `tcpm-source-psy` + `upower`（电量/电压/温度/循环数/在线状态） |
| **USB-C & DP** | Qualcomm `a600000.dwc3` + QMP Combo PHY (`88e8000`) + OnSemi `NB7VPQ904M` + `FSA4480` | `i2c-2 @ 0x19` (`&i2c4`), `i2c-4 @ 0x43` (`&i2c15`), `ae90000.displayport-controller` | 无 | ✅ **P5 已完全打通**：USB 3.0 `super-speed` OTG/PD + `nb7vpq904m` + `qcom-qmp-combo-phy` + `msm-dp-display` (`DP-1`, `svid=0xff01 vdo=0x00001c46`) |
| **视频硬编解** | Qualcomm Venus (IRIS2) | `aa00000.video-codec` (`/dev/video0`, `/dev/video1`) | `/lib/firmware/qcom/sm8250/lenovo/j716f/venus.mbn` (`VIDEO.VPU.1.0-00093-PROD-1`) | ✅ **P5 已完全打通**：`qcom-venus` + `patches/0009`（H.264/HEVC/VP9 硬解 + H.264/HEVC/VP8 硬编） |
| **传感器** | SLPI（**BOSCH `bmi220`** 加速度/陀螺仪 + **Lite-On `ltr308`** 环境光 + **amsAG `tmf8801`** ToF 接近 + **`mmc56x3x` / Rotation Vector** 指南针） | remoteproc (`slpi`) + `/dev/fastrpc-sdsp` | `slpi.mbn` + 只读提取自 `dsp_a`/`persist` 的 `/usr/share/qcom/sm8250/lenovo/j716f/` | ✅ **P4 已打通**：`hexagonrpcd` + `libssc 0.4.4` + `iio-sensor-proxy 3.9`（含早期 `Claim` 修复补丁） |
| **PMIC** | PM8150 / PM8150B / PM8150L / PM8009 | SPMI | 无 | 主线成熟：`qcom-rpmh-regulator` / `spmi-pmic-arb` |

---

## 4. `live_fdt.dts` 反编译深度核验结果（已完成 ✅）

> 来源：`dtc -q -I dtb -O dts` 反编译 `device-dump/live_fdt.dtb`（34,269 行），并与上游 Linux `v6.18.71` 的 `sm8250.dtsi` 逐项比对。

### 4.1 物理内存与 `reserved-memory` 全量布局

- **物理内存 Banks**（`ddr_device_type = <0x08>`，总计 ~5.95 GiB）：
  - Low Bank：`0x00000000_80000000` ~ `0x00000000_bcc00000`（`0x3cc00000` = 972 MiB，与 High Bank 之间存在 52 MiB 空洞）
  - High Bank：`0x00000000_c0000000` ~ `0x00000002_00000000`（`0x140000000` = 5 GiB）

| 保留区名称 | 起始物理地址 | 大小 | 属性 | 与主线 `sm8250.dtsi` 差异 |
| :--- | :--- | :--- | :--- | :--- |
| `hyp_mem` | `0x80000000` | `0x00600000` (6 MiB) | `no-map` | 一致 |
| `xbl_aop_mem` | `0x80700000` | `0x00160000` | `no-map` | 一致 |
| `cmd_db` | `0x80860000` | `0x00020000` | `qcom,cmd-db`, `no-map` | 一致 |
| `res_xbl_uefi_log_region` | `0x80880000` | `0x00014000` | `no-map` | **新增保留**（原厂独有） |
| `smem_mem` | `0x80900000` | `0x00200000` | `no-map` | 一致 |
| **`removed_mem`** | **`0x80b00000`** | **`0x05700000` (87 MiB)** | `no-map` | **⚠️ 关键差异！主线 `sm8250.dtsi` 仅预留 `0x5300000`，少 4 MiB (`0x85e00000..0x86200000`)，板级 DTS 必须覆写为 `0x5700000` 防 TZ/XPU 崩溃！** |
| `camera_mem` ~ `cdsp_secure_heap` | `0x86200000` ~ `0x90500000` | 与 `sm8250.dtsi` 逐项一致 | `no-map` | 全部一致（`cdsp@87800000/0x1400000`, `slpi@88c00000/0x1500000`, `adsp@8a100000/0x1d00000`, `spss@8be00000/0x100000`, `cdsp_secure_heap@8bf00000/0x4600000`） |
| **`cont_splash_mem`** | **`0x9c000000`** | **`0x02300000` (35 MiB)** | `no-map` | **板级新增**；承载 ABL `2560×1600×32bpp` (`a8r8g8b8`, stride `10240`) `simple-framebuffer` |
| `dfps_data_region` | `0x9e300000` | `0x00100000` (1 MiB) | `no-map` | 板级新增（预留防覆盖） |
| `boot_log_region` | `0xb0000000` | `0x00080000` (512 KiB) | `no-map` | 板级新增（ABL 引导日志区；ramdisk 紧贴其下方 `~0xafebd000` 加载） |
| **`ramoops`（主线调试区）** | **`0xb0100000`** | **`0x00200000` (2 MiB)** | `ramoops`, `no-map` | **⚠️ 核验结论：原厂安卓内核未开启 `CONFIG_PSTORE`，`live_fdt.dts` 中无 `ramoops` 节点。主线将其置于 `0xb0100000`（紧邻 `boot_log_region` 之上、Low Bank 安全区内，避开 `boot_log` 与 `initrd`），`record-size=0x10000`, `console-size=0x100000`, `pmsg-size=0x40000`, `ecc-size=16`。若崩溃重启，需进 fastboot 引导主线已知可用镜像读取 `/sys/fs/pstore/*`。** |

### 4.2 显示面板 `rm692e6_edo_amoled_cmd` 精确参数与主线 `rm69380` 差异

实机 `cmdline` 明确激活 **`qcom,mdss_dsi_rm692e6_edo_amoled_cmd`**（`live_fdt.dts` 同时存在 `rm69380` 与 `rm692e6` 两个面板节点，本机面板为 **RM692E6**）：

- **拓扑与时序（与 RM69380 相同）**：
  - 双 DSI 命令模式（`dsi0 @ 0xae94000`, `dsi1 @ 0xae96000`，PHY `0xae94400` / `0xae96400`，各 4 lanes，RGB888 24bpp，`burst_mode`，`dcs-cmd-by-left`，topology `<2 0 2>`）。
  - 单 DSI 宽 `1280` (`0x500`) × 双路 = **`2560 × 1600`**（原生横屏），`HFP=32`, `HPW=12`, `HBP=38`, `VFP=20`, `VPW=4`, `VBP=8`。支持 **90 Hz**（`timing@0`）与 **60 Hz**（`timing@1`），动态切帧 DCS：`fe 40` → `bd 01`（90Hz）/ `bd 05`（60Hz）→ `fe 00`。
  - 背光：DCS `0x51` 11-bit（`0x0001..0x07ff`，最大 `2047`；高亮模式 `0x0fff`）。
- **控制 GPIO 与供电轨（已全部核实）**：
  - `TE`：`TLMM GPIO 66` (`0x42`)
  - `RESET`：`TLMM GPIO 75` (`0x4b`)，复位时序 `HIGH 15ms → LOW 10ms → HIGH 30ms`
  - `EN`（`platform-en-gpio`）：`TLMM GPIO 60` (`0x3c`)
  - `vddio`：`PM8150 L14` (`vreg_l14a_1p88`, `1.800–1.880 V`，实机设定 `1.880 V`)
  - `vdd` (VCI)：`PM8150L L11` (`vreg_l11c_3p3`, `3.104–3.304 V`，实机设定 `3.300 V`)
  - `avdd`：`display_gpio_regulator@1`（`regulator-fixed`, `5.5 V`, **`TLMM GPIO 61`** (`0x3d`) `GPIO_ACTIVE_HIGH`, `regulator-boot-on`, ramp `233 us`）
  - `lab` / `ibb` / `oledb`：`PM8150L @ 5` `qcom,amoled`（`ab@de00` 4.6–6.1V、`ibb@dc00` 0.8–5.4V、`oledb@e000` 4.925–8.1V，均为 `qcom,swire-control` 由面板单线协议控制）
  - DSI 控制器/PHY：`vdda-1p2` = `PM8150 L9` (`1.2 V`)、`vdda-0p9` = `PM8150 L5` (`0.88 V`)
- **⚠️ 与主线 `panel-raydium-rm69380.c` 的关键 DCS 差异（P2 已合入 `patches/0001`）**：
  - 主线 `panel-raydium-rm69380.c` 写入的是 RM69380 序列（`fe d4 / 00 80 / fe d0 / 48 00 / fe 26 / 75 3f / 1d 1a`；关屏延时 `35ms + 20ms`）。
  - **本机 RM692E6 初始化序列（LP 模式，必须用 `0x39` DCS Long Write）**：
    `fe a1` → `b1 04` → `cd 6b` → `ce bb` → `fe d1` → `b4 01` → `fe 40` → `b2 3f` → `fe 26` → `a4 1a` →（60Hz 额外写 `fe 40`, `bd 05`）→ `fe 00` → `53 28` → `c2 08` → `35 00` → `51 07 ff` → `11 00`（延时 `20ms`）→ `29 00`（延时 `36ms`）。
  - **本机 RM692E6 关屏序列（HS 模式）**：`28 00`（延时 **`120ms`**）→ `10 00`（延时 **`100ms`**）。
- **✅ P2 主线实机验证与关键硬件坑点总结（`patches/0001` + `patches/0002`）**：
  1. **RM692E6 面板驱动（`patches/0001-drm-panel-raydium-rm69380-add-rm692e6.patch`）**：
     - 必须使用 **DCS Long Write (`0x39`)** 发送页面切换与寄存器配置（原厂 `live_fdt.dts` 全部以 `0x39` 发送；主线短写会导致部分寄存器未生效）。
     - 开启 `MIPI_DSI_CLOCK_NON_CONTINUOUS`，采用 `1.200 GHz` 对齐时序（`HFP=64 / HPW=24 / HBP=76`，`htotal=2724`, `vtotal=1632`, `clock=400101 kHz`, 精确 `90.00 Hz`），初始背光 `1023`（11-bit max `2047`）。
     - **严禁在 `mdss_dsi0/1` 上声明 `qcom,sync-dual-dsi`**（本机为 `dcs-cmd-by-left`，仅需 `qcom,dual-dsi-mode` + `qcom,master-dsi`）。
     - 补齐 `refgen: regulator@88e7000`（`qcom,sm8250-refgen-regulator`, `CONFIG_REGULATOR_QCOM_REFGEN=y`）并绑定到 `&mdss_dsi0` / `&mdss_dsi1` 的 `refgen-supply`，消除 `supply refgen not found` 告警。
  2. **SM8250 双 DSI CMD + DPU 6.0 五项主线内核修复（`patches/0002-drm-msm-sm8250-dual-dsi-cmd-fixes.patch`）**：
     - **`HS_TX_TIMEOUT` (`REG_DSI_HS_TIMER_CTRL` `0xb8`)**：硬件复位默认 `0x0000ffff` 在 `150 MHz` byteclk 下仅 `436 µs`，远小于单帧 CMD 突发耗时（`10.24 ms`）；在 `dsi_ctrl_enable()` 写入 `0x000fffff` 彻底清零 `TO` 超时。
     - **7nm DSI PHY 首次使能漏写 `PLL_SYSTEM_MUXES = 0xc0`（右半屏 `DSI1` 黑屏根因）**：上游 `dsi_7nm_phy_enable()` 置 `pll->pll_enable_cnt = 1` 时未写 `REG_DSI_7nm_PHY_PLL_SYSTEM_MUXES = 0xc0`，导致后续 `dsi_pll_enable_pll_bias()` 直接跳过，使双 DSI 绑定模式下 `DSI1` 物理层未收到主 PLL0 共享时钟、右半屏 `1280×1600` 全黑。在 `dsi_7nm_phy_enable()` 补写 `0xc0`（`ndelay(250)`）并在 `dsi_7nm_phy_disable()` 对称清零后，冷启及 DPMS 息屏/亮屏后 `DSI0`/`DSI1` 均稳定全屏 `2560×1600@90Hz` 点亮。
     - **7nm DSI PLL 活态重配导致 `PLL_UNLOCKED` / `cmd dma tx failed -110` / DPMS 失锁**：`dsi_link_clk_set_rate_6g()` 仅对 `byte_clk_rate` 取整而未对 `pixel_clk_rate` 取整（`200,050,500` vs `200,050,488`，12 Hz 偏差），导致每次 DCS 传输和 `dsi1` 上电都会在运行中的 `dsi0` PLL 上重编程 VCO；通过取整 `pixel_clk_rate`、在 `msm_dsi_host_xfer_prepare()` 中对已 `power_on` 主机跳过 `link_clk_set_rate()`，以及在 `dsi_pll_7nm_vco_set_rate()` 对已锁定且频差 `< 1000 Hz` 的目标直接返回 `0` 彻底根除。
     - **双 LM `2560×1600@90Hz` `CMD_MDP_FIFO_UNDERFLOW`**：主线 `sm8250_dpu_caps.max_linewidth = 4096` 使整幅 `2560px` 仅分配单条未切分 `sspp_0` 喂给双 LM 导致 18 µs 内欠载；下调 `max_linewidth = 2048` 强制左右拆源，配合 `danger_lut_tbl = {0xff, 0xffff, 0x0}` 及 `dpu_core_perf.c` 对齐原厂 `qcom,sde-min-core-ib-kbps = 4800000`（`4.8 GB/s`），所有欠载与超时归零。
     - **UBWC 2560px 桌面扫描（GNOME/Mutter `-E2BIG` 根因）**：`max_linewidth = 2048` 下单 SSPP SmartDMA multirect 对 UBWC 的单矩形宽度上限为 `max_linewidth / 2 = 1024 < 1280`，导致 `gnome-shell` 提交 `XR30 + UBWC` (`0x500000000000001`) 帧缓冲时 `drmModeAtomicCommit` 返回 `-E2BIG`。在内核命令行（`pack-boot-p1.sh`）及 `/etc/modprobe.d/msm-dpu.conf` 双重固化 **`msm.dpu_use_virtual_planes=1`** 后，DPU 自动为 `2560x1600` UBWC 平面分配双完整 SSPP（`sspp_8` + `sspp_9` → `LM0` + `LM1`），实机锁定 **90.0 Hz**、0 欠载、0 `Page flip failed`。

### 4.3 I2C 总线基地址与主线 `sm8250.dtsi` 精确映射

| Android 运行时总线 | MMIO 物理基地址 | QUPv3 包装器 / SE | 主线 `sm8250.dtsi` 标签 | 时钟频率 | 挂载器件、中断/复位 GPIO 与供电轨 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `i2c-5` | `0x00984000` | `qupv3_0` / SE1 | **`&i2c1`** | `1 MHz` | `ptp@60` (`hid-over-i2c` Lenovo TouchPad，IRQ `TLMM GPIO 14` 下降沿，`vdd=L16A`, `vddl=L8C`, `hid-descr-addr=0x01`) |
| `i2c-6` | `0x0098c000` | `qupv3_0` / SE3 | **`&i2c3`** | `400 kHz` | `bq27541@55` (`ti,bq27541` 电量计) |
| `i2c-2` | `0x00990000` | `qupv3_0` / SE4 | **`&i2c4`** | `400 kHz` | 4× `cs35l41@40..43`（共用 `reset=TLMM GPIO 131`，IRQ `GPIO 67/113/126/68`，`VA=L16A`）；`keyboard@61`（`hid-over-i2c`，IRQ `TLMM GPIO 11`，`vdd=L16A`, `vddl=L8C`, `hid-descr-addr=0x01`）；`redriver@19`（`onnn,redriver`，`vdd=L16A`） |
| `i2c-7` | `0x00a94000` | `qupv3_1` / SE5 (SE13) | **`&i2c13`** | `400 kHz` | **`goodix-gt738x@5d`**（实机激活，`reset=TLMM GPIO 38`, `irq=TLMM GPIO 39` 下降沿，`vdd=L1C`, `vddio=L14A`, `avdd=L13A`，2560×1600，`swap-axis`, `x2x`）；`st_fts@49`（备用节点） |
| `i2c-4` | `0x00884000` | `qupv3_2` / SE1 (SE15) | **`&i2c15`** | `400 kHz` | `smb1390@10`（`qcom,i2c-pmic`，SPMI PM8150B 中断）；`hl6111r@25`；`es7210@40`（`vd=L16A`, `vp=L8C`）；`fsa4480@43`；`rtc6226@64`（`fmint=GPIO 51`, `vdd=BOB`, `vio=S4A`） |
| `i2c-8` | MDSS DP AUX | DisplayPort AUX | DP AUX | — | `sde_dp_aux` |

### 4.4 PCIe0、QCA6390 Wi-Fi/BT、UART 与 USB 控制器基地址

| 子系统 | MMIO 基地址 | 主线 `sm8250.dtsi` 标签 | 关键引脚、中断与供电轨（实机 `live_fdt.dts` 核实） |
| :--- | :--- | :--- | :--- |
| **PCIe0 (QCA6390 WLAN)** | `0x01c00000`（PHY `0x01c06000`） | `&pcie0`, `&pcie0_phy` | `perst=TLMM GPIO 79`, `wake=TLMM GPIO 81`, `clkreq=GPIO 80`; PHY 供电 `L5A (0.88V)` + `L9A (1.2V)` |
| **QCA6390 PMU** | — | `qcom,qca6390-pmu` | `wlan-en=TLMM GPIO 20`, `bt-en=TLMM GPIO 21`, `sw-ctrl=TLMM GPIO 124`; 供电：`S6A (0.95V aon)`, `PM8009 S2 (0.95V dig)`, `S4A (1.8V io)`, `S5A (1.9V rfa1)`, `S8C (1.35V rfa2)`, `L5C (1.8V ant-sw)`, `L16A (3.0–3.3V bt-asd)` |
| **蓝牙 HS-UART** | `0x00998000`（QUP0 SE6） | `&uart6` | 4 线流控 `GPIO 16 (CTS)`, `GPIO 17 (RTS)`, `GPIO 18 (TX)`, `GPIO 19 (RX/Wakeup)` |
| **调试串口 UART** | `0x00a90000`（QUP1 SE4） | `&uart12` | `GPIO 34 / 35`（对应 `earlycon=msm_geni_serial,0xa90000`；`uart2 @ 0x988000` 在原厂被禁用） |
| **USB-C DWC3** | `0x0a600000`（wrapper `0x0a6f8800`） | `&usb_1`, `&usb_1_dwc3` | HS PHY `0x088e3000` (`L5A`/`L12A`/`L2A`)；QMP USB3+DP Combo PHY `0x088e8000` (`L18A`/`L9A`)；Type-C PD PHY 位于 `PM8150B @ 0x1700` |
| **内置 UFS** | `0x01d84000`（PHY `0x01d87000`） | `&ufs_mem_hc`, `&ufs_mem_phy` | `vcc=L17A (2.50–3.00V)`, `vccq=L6A (1.2V)`, `vccq2=S4A (1.8V)`, `phy=L5A (0.88V) + L9A (1.2V)`；P0 主线实测识别 KIOXIA `THGJFAT0T44BAILB` 全部 6 LUN（`sda`–`sdf`） |

### 4.5 ZUI 15.0.485 原厂 ABL（`LinuxLoader.efi`）引导机制与主线适配（P0 实机反汇编核实）

对原厂 `TB_J716F_ZUI_15.0.485` 的 `abl.elf`、`vbmeta.img` 与 `dtbo.img` 反汇编与实机验证结论：

1. **Bootloader Fastboot 裁剪**：Bootloader 模式（`is-userspace: no`）禁用 `boot`、`flash`、`set_active`，仅允许 `getvar`、`reboot`、`reboot fastboot`。刷写副槽 `boot_b` 与切换槽位必须通过 `fastboot reboot fastboot` 进入用户态 `fastbootd`（`is-userspace: yes`，由原厂 `recovery` 提供）。
2. **AVB 长度与镜像头要求**：`vbmeta.img` 中 `boot` 为 `HASH` 描述符（`image_size = 42,291,200 B ≈ 40.33 MiB`），解锁状态下 ABL 允许哈希校验失败继续启动，但 `boot_b` 有效负载须保持在 **40 MiB 以内** 防止被 AVB 截断；`os_version` + `os_patch_level` 建议对齐原厂 `11.0.0 / 2023-12-01`（`0x1600017c`）。
3. **64 位 DTB 精确匹配掩码与 `dtbo_b` 叠加冲突**：ZUI 15.0.485 `LinuxLoader.efi` 将 `ExactMatch` 掩码升级为 64 位 `0x0035_5555_5555_0000`（覆盖 16 个 PMIC 槽位），常规主线 DTB 无法跳过 `dtbo_b`（`entry[1]`, `qcom,board-id = <0x2010008 0>`）叠加，导致 `ufdt_apply_overlay` 失败退回 FastBoot。
4. **免改 `dtbo_b` 的零侵入链式引导（`tools/dtb-shim`）**：`scripts/pack-boot-p0.sh v2-shim` 以原厂 `dtb[0]` 作为 bootimg v2 的 `--dtb` 让 ABL 走完原厂 `dtbo_b` 正常路径后移交控制权；2.1 KB 独立位置无关 ARM64 垫片（`tools/dtb-shim/`）在 EL1 读取 ABL FDT 中的 `linux,initrd-start/end` 与内存区间并原位写入内嵌主线 `sm8250-lenovo-j716f.dtb`，再将主线 `Image` 重定位至 2 MiB 对齐地址并跳转。全程不修改 `dtbo_b`、`vbmeta_b`、`boot_a` 等任何原厂分区。
5. **P0 实机附加观测**：
   - `arm-smmu 15000000.iommu` 在 P0 尚无 `mdss` 节点时报告 `preserved 0 boot mappings`，会中断 ABL 移交的 DPU 连续 DMA（OLED 保持常亮但仅顶/底局部刷新），将在 P2 启用原生 `mdss` + `rm692e6` DRM/KMS 后彻底解决。
   - `pstore/ramoops@b0100000`（2 MiB, `ecc-size=16`）在暖重启及 10s 电源键硬复位后均可无损保留 `console-ramoops-0` 与 `dmesg-ramoops-0`（`ECC: No errors detected`）。
   - `reboot=panic_warm` 在主线 PSCI 下不会自动触发复位（会停在 panic 现场），P1 已移除该参数并启用 `CONFIG_POWER_RESET_QCOM_PON=y` + `CONFIG_REBOOT_MODE=y`；实机验证 `qcom-pon`（`pon@800`, `mode-bootloader = <0x2>`）可通过 `LINUX_REBOOT_CMD_RESTART2("bootloader")` **免按物理键直接重启进 FastBoot Mode**。
   - **P1 实机遥测与 P4 线索**：`bq27541-0` 电量计已工作（实测 `100% Full`, `4.347 V`, `28.2 °C`, `360 cycles`, `7533/8400 mAh`）；`rtc-pm8xxx` (`rtc0`)、电源/音量键均已绑定；`journalctl -b -p err` 全程仅见 `cpu cpu7: Voltage update failed freq=3187200`（SM8250-AC 3.187 GHz Prime 核 OPP 调压待 P4 CPU DVFS 阶段细调）。
6. **⚠️ ZUI 15 ABL A/B 槽位 7 次重试计数与 `HandleActiveSlotUnbootable` 实锤（P2 实机反汇编核实）**：
   - 每次执行 `fastboot set_active b` 后，ABL 将 `boot_b` 的 UFS LUN4 GPT 属性置为 `retry=7, successful=0, unbootable=0`；由于主线 Linux 未运行 Android `bootctrl` 标记 `successful=1`，每次 Linux 重启 `FindBootableSlot()` 都会将 `retry` 减 1，第 7 次耗尽后标为 `unbootable=1`。
   - 反汇编 ZUI 15 `LinuxLoader.efi` 证实：`HandleActiveSlotUnbootable()` 仅在备用槽 `boot_a` 同时满足 **`successful=1`（bit 54）且 `unbootable=0`（bit 55）** 时才允许自动回退 `slot a`；否则直接返回 `EFI_LOAD_ERROR` 停在无 `set_active` 命令的 Bootloader Fastboot。
   - **已永久根治（双保险）**：
     1. 通过 9008 微创修复 UFS LUN4 GPT 中 `boot_a`（`0x007b000000000000`, `succ=1`）与 `boot_b`（`0x007f000000000000`, `act=1, retry=7, succ=1, unboot=0`）两个属性位（原始 GPT 已备份至 `backups/edl-gpt4-20261227/`），并更新 `scripts/boot-test.ps1` 在 `slot b` 已激活且可引导时跳过重复 `set_active b`；
     2. 在 Ubuntu 系统内部署开机原生 `bootctrl` 等效服务 `scripts/rootfs/j716f-mark-boot-successful` + `j716f-mark-boot-successful.service`：每次成功进入 `multi-user.target` 后按 `/dev/disk/by-partlabel/boot_b` 动态定位 UFS LUN4 并严格校验主/备 GPT CRC32；标志位已正常时零写入退出，仅在从安卓切回 Linux 被 `set_active b` 清零 `successful` 后自动恢复 `boot_b` 与 `boot_a` 的 `successful=1`，彻底杜绝 7 次重试耗尽。

### 4.6 Adreno 650 GPU 固件与用户态图形栈（P2 已验证 ✅）

- **固件组合（缺一不可）**：
  - `/lib/firmware/qcom/a650_sqe.fw`：**上游 `linux-firmware` v274**（原机 Android 11 附带的旧版 `a650_sqe.fw` 缺少主线 Mesa 25.x 所需 opcode，必须使用上游版）。
  - `/lib/firmware/qcom/a650_gmu.bin`：上游 `linux-firmware`。
  - `/lib/firmware/qcom/sm8250/lenovo/j716f/a650_zap.mbn`（及 `.mdt/.b00..b02`）：**必须使用本机 `/vendor/firmware/` 提取的联想签名 ZAP 固件**（受硬件 TZ 验签约束）。
- **实测图形栈指标（Ubuntu 24.04.5 LTS + Mesa `25.2.8-0ubuntu0.24.04.5`）**：
  - OpenGL / GLES：`freedreno` / `FD650` — **OpenGL 4.6 Core/Compatibility + OpenGL ES 3.2**（GBM / Wayland / Surfaceless 全平台硬解）。
  - Vulkan：**`Turnip Adreno (TM) 650`** — **Vulkan 1.3.318**（`PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU`）。
  - Live GNOME 46 Wayland 实测：`glmark2-wayland` Score = **`1232`**（`build 1678 / texture 1787 / shading 1713 / terrain 216 / ideas 772 FPS`），全程 0 GPU hang / 0 SMMU fault。

### 4.7 P3 关键外设实机适配记录（2026-12-27 已验证 ✅）

1. **QCA6390 Wi-Fi 6 + 蓝牙 5.2（`qca6390-pmu` + `&pcie0` + `&uart6`）**：
   - `vddpmu-supply` 必须绑定 **`vreg_s2f_0p5` (`PM8009 S2`)** 并将其下限设为 `950 mV`（原厂 `vdd-wlan-dig`），同时将 `vreg_s6a_0p95` (`0.95V`)、`vreg_s5a_1p9` (`1.90V`)、`vreg_s8c_1p35` (`1.35V`) 下限对齐原厂电压，并将 `vreg_l5c_1p8` (`wlan-ant-switch` `1.80V`) 设为常开以保证 RF 天线开关增益。
   - `ath11k_pci` 搭配 `patches/0003`（禁用不稳定 ASPM L0s、复位前后保持 ASPM 关闭、WMI/TX 死锁自动复位）与 `scripts/prep-p3-firmware.py` 封装的 `board-2.bin`/`board.bin`，实机扫描 5 GHz/2.4 GHz 信号强至 `-39/-47 dBm`。
   - `hci_qca` (`&uart6`) 切勿重复声明 `enable-gpios`（已由 `qca6390-pmu` 接管 `GPIO 21`）；由于 `htnv20.bin` 的 `BD_ADDR` 标签为空，必须在 DTS 中配置 `local-bd-address` 并合入 `patches/0004` 禁用 QCA6390 有缺陷的 LE Extended Scan/Create Connection，BlueZ 即可正常枚举 `hci0` 并扫描周边设备。
2. **Goodix GT738x 触控屏 + MPP 1.51 手写笔（`&i2c13 @ 0x5d`）**：
   - 实机芯片为 16-bit 寄存器协议（非 Berlin 32-bit），在主线 `goodix.c` 上经 `patches/0005` 扩展支持 `0x824E` 事件块、`0x8050` 444B 配置（切片自本机 `goodix_cfg_group.bin` `ic=phoneix pid=7386`）与第 3 路供电 `avdd-supply = <&vreg_l1c_1p8>`（`PM8150L LDO1` 即 RPMh `ldoc1`）。
   - `&i2c13` 需降速至 **`100 kHz`** 并启用 `&qup_i2c13_default { bias-pull-up; }`；`irq-gpios` (`GPIO 39`) 与 `reset-gpios` (`GPIO 38`) 必须为 `GPIO_ACTIVE_HIGH` 以确保复位选址 `0x5d`，中断触发为 `IRQ_TYPE_EDGE_FALLING`。
3. **联想磁吸键盘 (`4-0061`, `17EF:610B`) & Elan 触控板 (`1-0060`, `04F3:3164`)**：
   - `GPIO 11`（键盘）与 `GPIO 14`（触控板）为开漏输出，需分别独立 `pinctrl` 启用 `bias-pull-up` 防浮空中断风暴。
   - 键盘与触控板 MCU 冷上电后需 `>300 ms` 才吐出有效 HID 描述符（否则读回 `bcdVersion=0x0000`），将触控板 `post-power-on-delay-ms` 调至 `500 ms`（键盘 `400 ms`）并配套开机/休眠双设备重绑守护（`j716f-kbd-rebind.service` + `j716f-i2c-hid-resume` 同时覆盖 `1-0060` 与 `4-0061`），冷启及休眠唤醒 100% 稳定在线。
4. **USB-C Type-C PD 3.0 + OTG 双角色（`&pm8150b_typec` + `&usb_1_dwc3`）**：
   - 启用 `vdd_5v_boost` (`PM8150B GPIO 2`)、`&pm8150b_vbus`、`&pm8150b_typec`、`fsa4480@43`（`patches/0006` 补 `vio` 供电）与 `&usb_1_dwc3` `dr_mode="otg"` + `role-switch-default-mode="peripheral"`，配套 `dwc3-qcom-legacy` OTG VBUS 覆盖钩子及 `99-j716f-udc-rebind.rules`，保持 `usb0` SSH 零中断的同时支持 OTG Host 自动切换。

### 4.8 P4 音频、CPU 满血 DVFS、电源温控与 SLPI 传感器实机适配记录（2026-12-27 已验证 ✅）

1. **CPU7 SM8250-AC `3.1872 GHz` DVFS 与温控**：
   - 在 `&cpu7_opp_table` 显式追加 `opp-3187200000`（`opp-hz = <3187200000>`, `opp-peak-kBps = <8368000 51609600>`），并开启 `QCOM_SPMI_ADC5`、`QCOM_SPMI_ADC_TM5`、`QCOM_SPMI_TEMP_ALARM`；实测 8 核满载稳定冲上 `3187200 kHz` 且 **0 次 `Voltage update failed`**，29 路热区全部在线。
2. **ADSP + 4× CS35L41 功放 + LPASS VA/TX 双路 MEMS 麦克风 + PipeWire/UCM2**：
   - 启用 `&adsp`（`adsp.mbn` 由 `scripts/prep-p4-firmware.py` 合并原机 `.mdt+.b*`）与内核内置 **`qcom_pd_mapper`**（`/etc/modules-load.d/j716f-dsp.conf` 自动加载），无需用户态 `pd-mapper` 即拉起 `msm/adsp/audio_pd` 与全部 APR 服务；`&cdsp` 因与 `&slpi` 存在 TZ PIL 并发鉴权冲突（`-22`）且 P4 无需 CDSP，在 DTS 中保持 `status = "disabled"`，确保 0 remoteproc 启动错误。
   - 4 颗 `CS35L41`（`4-0040..4-0043`, Rev B2, `cirrus,subsystem-id="j716f"`, 共用 `GPIO 131` 复位）全部加载原机 Cirrus DSP1 保护固件（`400a4 v0.29.0`）；`&q6asmdai` (`dai@0..2`) + `&q6afedai` (`PRIMARY_MI2S_RX` SD1 / `PRIMARY_MI2S_TX` SD0) + `patches/0007..0008`（J716F 4×CS35L41 + DMIC GPIO 控制 + ES7210 + Q6ASM 24-bit 扩展）+ `scripts/rootfs/ucm2/` 构成完整 PipeWire 音频链路，实测 ALSA/PipeWire 静音回放与双麦实录音 100% 通过。
3. **SLPI 传感器栈（`hexagonrpcd` + `libssc 0.4.4` + `iio-sensor-proxy 3.9`）**：
   - 从 UFS `dsp_a`、`persist`、`super (vendor_a)` **严格只读复制** DSP 动态库与 269 份预编译传感器 registry 至 Ubuntu TF 卡 `/usr/share/qcom/sm8250/lenovo/j716f/` 与 `/var/lib/lenovo-j716f/persist/sensors/`（UFS 全程零写入）。
   - **关键坑点 1（`sns_reg_version` 与只读 `sensors/config/`）**：原厂 SLPI 依赖 `persist/sensors/registry/sns_reg_version`（`version=1`），否则报 `SNS_REG_INIT` 崩溃；通过 `scripts/rootfs/sensors/hexagonrpc-sns-reg-version.patch` 映射该文件并保持 `sensors/config/` 为空目录，使 SLPI 直接加载 269 份预编译 registry。
   - **关键坑点 2（`iio-sensor-proxy 3.9` 上游早声明竞态）**：`libssc` 的 `*_new_sync()` 在 `find_sensors()` 期间转动主 `GMainContext`，导致 GNOME 提前发来的 `ClaimAccelerometer()` 在传感器未完成 `open()` 前就将客户端计数置 1，从而永久跳过 `driver_set_polling(TRUE)`；通过 `scripts/rootfs/sensors/iio-sensor-proxy-ssc-early-claim.patch` 在 `name_acquired_handler()` 补拉轮询根治。
   - **关键坑点 3（横屏坐标变换与 SSR 自愈）**：实机 `BOSCH bmi220` 以 Android 竖屏加速度（proper acceleration）输出，`81-j716f-ssc-sensors.rules` 配置 `ACCEL_MOUNT_MATRIX="0, 1, 0; -1, 0, 0; 0, 0, -1"` 正确映射至原生 `2560×1600` 横屏 `normal / vertical`；`10-j716f-ssc.conf` 配置 `BindsTo=hexagonrpcd-sdsp.service` 实现冷启自动联调与 SSR 恢复自愈，全部 4 类传感器（`bmi220`、`ltr308`、`tmf8801`、`Rotation Vector` 指南针）冷启稳定上线。

### 4.9 P5 进阶特性实机适配记录（2026-12-27 已验证 ✅）

1. **4 扬声器独立声学调音（`cs35l41-dsp1-spk-prot{1..4}.bin`）**：
   - 验证从原机提取的 4 份 `prot1..4.bin` 具有互不相同的 MD5 校验和；在 DTS 中为 `spk_amp1..4` 分别设置 `cirrus,subsystem-id = "j716f-1".."j716f-4"`，并由 `scripts/prep-p5-firmware.py` 生成对应符号链接，确保 4 颗功放按左右上下腔体独立加载专属保护与 EQ 参数。
2. **Qualcomm Venus IRIS2 硬件视频编解码（`&venus` + `patches/0009`）**：
   - 由 `scripts/prep-p5-firmware.py` 合并原机 `venus.mdt+.b*` 生成 1.97 MiB `venus.mbn`（固件版本 `VIDEO.VPU.1.0-00093-PROD-1`）。
   - **关键坑点（IRIS2 `1.0-00093` H.264 EOS SFR 崩溃）**：上游 `venus/vdec.c` 仅对 `<= 1.0-00087` 跳过空 EOS `device_addr`，在 TB-J716F 的 `1.0-00093` 上发送带非零 `device_addr` 的空 H.264 EOS ETB 会触发 VPU `VppDec` 空指针异常（`IP=0x3bcd4, FA=0x0, cause=0x6`），而传入 `device_addr=0` 又会被 `1.0-00093` 静默忽略导致流永不结束。`patches/0009-media-venus-sm8250-iris2-null-eos-addr.patch` 在 IRIS2 H.264 排空路径改用 `HFI_FLUSH_ALL` 并合成 `V4L2_BUF_FLAG_LAST` + `V4L2_EVENT_EOS`，经 GStreamer 与 FFmpeg 实测 H.264 / HEVC / VP9 硬解及 H.264 硬编全部通过且 **0 Venus 固件错误**。
3. **USB 3.0 SuperSpeed QMP Combo PHY + OnSemi `NB7VPQ904M` + DisplayPort Alt Mode**：
   - 实机 `i2cdump 4 0x19` 证实 `redriver@19` 为 OnSemi **`NB7VPQ904M`**（`vcc-supply = <&vreg_l16a_3p0>`）；`&usb_1_qmpphy`（`vdda-phy = L9A 1.2V`, `vdda-pll = L18A 0.9V`）需显式添加 **`mode-switch;`** 以让 `nb7vpq904m` 的 `fwnode_typec_mux_get()` 成功转发 USB3/DP 模式切换。
   - 移除 `&usb_1` 的 `qcom,select-utmi-as-pipe-clk` 与 `&usb_1_dwc3` 的 USB2-only 覆盖，打通 `mdss_dp` (`data-lanes = <0 1>`) → `usb_1_qmpphy` (`aux_bridge.0`) → `nb7vpq904m@19` (`aux_bridge.1`) → `pm8150b_typec` (`aux_hpd_bridge.0`, `svid=0xff01, vdo=0x00001c46`) 与 `fsa4480@43` (SBU/AUX) 完整图谱。实测 UDC 自动协商为 USB 3.0 `super-speed`，`DSI-1` 与 `DP-1` 双 DRM 连接器就绪且 **0 deferred probes**。
4. **`s2idle` 休眠与 `rtcwake` 唤醒及无损 A/B 双系统切换**：
   - 连续多轮 `rtcwake -d rtc0 -m freeze` 休眠/唤醒均 `rc=0`（`suspend_stats: fail=0`），唤醒后 USB 3.0 `usb0`、`wlp1s0`、`hci0`、`DSI-1`、Goodix 触控、磁吸键盘/触控板、SLPI 传感器、Venus 编解码与 QDSP6/CS35L41 音频全部无损自愈。

### 4.10 P6 原生前后摄像头（Ubuntu 官方「相机」+ Adreno 650 GPU ISP + VCM 自动对焦 + 手电筒）与 6 GiB 内存优化（2026-12-27 已验证 ✅）

1. **摄像头硬件拓扑、光学马达、EEPROM 标定与系统手电筒（只读解析自 `live_fdt.dts` 与本机 `vendor_a` Chromatix 标定库）**：
   - **后置 13MP 主摄（`cam-sensor0`）**：OmniVision **`OV13B10`**（`0x560d42` / `0x560d44`），挂载 `&cci0_i2c0 @ 0x36` → `&camss` **`csiphy0`**（`port@0`, `clock-lanes = <7>`, `data-lanes = <0 1 2 3>`），`MCLK0 = GPIO 94`（`19.2 MHz`），`RESET0 = GPIO 93`（`GPIO_ACTIVE_LOW`），供电 `avdd = L5F (2.8V)`, `dvdd = L1F (1.2V)`, `dovdd = L7F (1.8V)`，`link-frequencies = 560 MHz`；物理模组相对横屏倒置 180°，DTS 配置 `rotation = <180>`（触发传感器硬件 `HFLIP+VFLIP`，保留 `SGRBG10` Bayer 序、零 CPU 损耗）；`patches/0011` 移除阻塞 Qualcomm CCI 的 `0x0103` 软复位与裁切 16:9 模式，仅保留全视场 4:3 原生 13MP（`4208×3120`）与硬件 2×2 合并 3.3MP（`2104×1560`, 30fps `vts_min`）模式，并将 `OV13B10_DGTL_GAIN_DEFAULT` 由原驱动写死的 `2560 (2.5×)` 修正为 **`1024 (1.0×)`**（噪声降低 ~8 dB、高光余量提升 +1.3 档）。
   - **后置 VCM 音圈自动对焦马达（`&cci0_i2c0 @ 0x0c`）**：Dongwoon **`DW9763`**（兼容 `dongwoon,dw9768` 主线驱动，`CONFIG_VIDEO_DW9768=m`），供电 `vin = L7F (1.8V)` + `vdd = L7C (2.85V)`，配置原厂 AAC3 阻尼参数（`aac-mode = <2>`, `clock-presc = <1>`, `aac-timing = <0x3f>`），经 `lens-focus = <&ov13b10_vcm>` 与 `ov13b10` 绑定为 `libcamera` 附属子设备。
   - **后置单机出厂校准 EEPROM（`&cci0_i2c0 @ 0x58`）**：`atmel,24c32`（`CONFIG_EEPROM_AT24=m`, `vcc = L7C 2.85V`, `read-only`）；实机无损读出 4096 字节单机 OTP（缓存至 `/var/lib/lenovo-j716f/camera-stock/rear_eeprom_otp.bin`）：AF 无穷远 = **`319`** DAC、微距 = **`597`** DAC、5000K 单机 vs Golden AWB 校准比 `calR = 1.049, calB = 0.964`。
   - **后置 LED 系统手电筒（`&pm8150l_flash` @ SPMI `0xd300`）**：`CONFIG_LEDS_CLASS_FLASH=m` + `CONFIG_LEDS_QCOM_FLASH=m`，实测 `white:flash-0`（`led-sources = <1>`, `max_brightness = 255`）为物理单颗白光 LED（`99-j716f-camera.rules` 授予 `video` 组 `0664` 写权限）；配套系统工具 `/usr/local/bin/j716f-flashlight` 与桌面入口 `手电筒`（`scripts/rootfs/camera/j716f-flashlight.desktop`，点击一键开关、右键支持高/中/低三档亮度及 GNOME 气泡通知）。
   - **前置 8MP RGB（`cam-sensor1`）**：Samsung **`S5K4H7`**（`lce_s5k4h7rgb`, 芯片 ID `0x487b`），挂载 `&cci1_i2c0 @ 0x10` → `&camss` **`csiphy2`**（`port@2`, `clock-lanes = <7>`, `data-lanes = <0 1 2 3>`），`MCLK2 = GPIO 96`（`24.0 MHz`），`RESET2 = GPIO 78`（`GPIO_ACTIVE_LOW`），供电 `avdd = L6F (2.8V)`, `dvdd = L3F (1.2V)`, `dovdd = L7F (1.8V)`，`link-frequencies = 366 MHz`，输出全视场 `3264×2448@30fps` RAW10 `SGRBG10_1X10`。
   - **关键内核稳定性修复**：`patches/0013`（`i2c-qcom-cci.c` 补 `pm_runtime_mark_last_busy`、`50 ms` autosuspend 避免双摄共用 `L7F` 切换毛刺、`cci_resume_runtime` 复位与单次 `-ETIMEDOUT` 重试）+ `patches/0012`（`camss-video.c` 启流失败对称回滚 subdev）。*(已识别但暂未启用的副摄：后置 5MP 超广角 `GC5035 @ 0x3f`；前置 IR `S5K4H7 IR`。)*
2. **Adreno 650 零拷贝 DMA-BUF GPU 计算 ISP + 中心加权自动对焦 + 原厂 Chromatix 标定（`scripts/rootfs/camera/libcamera-v0.5.2-j716f.patch`）**：
   - 彻底聚焦 **Ubuntu 官方「相机」（GNOME Snapshot `46.2`）** 唯一入口，移除所有自研相机应用及 IPC 侧信道代码，将全部画质与对焦能力内聚到透明的 `libcamera` + PipeWire 系统层。
   - 从只读 `vendor_a` 原厂高通 Chromatix 二进制精确提取前后双摄全部 **6 色温 3×3 CCM**（`2300K–6500K`）及 **双照度（日光/弱光）17×13×4 镜头阴影网格 LSC**（通道步长 222 float），打包至 `ov13b10.yaml`、`s5k4h7.yaml` 与 `j716f_factory_tuning.h`。
   - **Adreno 650 GLES 3.2 Compute GPU ISP（`DebayerGpu`）**：运行时 `dlopen` `libgbm.so.1`/`libEGL.so.1`/`libGLESv2.so.2`（支持 `LIBCAMERA_SOFTISP_CPU=1` 一键回退 CPU），通过 `/dev/dri/renderD128` + `EGL_PLATFORM_GBM_KHR` + `DRM_FORMAT_MOD_LINEAR` **零拷贝 DMA-BUF `imageStore(rgba8)`** 直接输出至 `libcamera` 缓冲区（兼容 PipeWire 严格 systemd 沙箱 `MemoryDenyWriteExecute=yes`）。
   - **前后摄最优取景管线与清晰度调优**：后摄采用 `2104×1560` 硬件 2×2 合并 + **5×5 Malvar-He-Cutler 高锐度去马赛克**（保留 `>=78%` 细节，实测 `23.4 ms/帧` 锁定 `29.8 fps`）；前摄采用 `3264×2448` 融合 `Pass12Quad` 光学 2×2 四合一（实测 `24.6 ms/帧` 锁定 `30.0 fps`）；后级集成 17×13×4 原厂 LSC + 6 色温 CCM → **光流运动门控零重影 3D 时域降噪** → 5-tap 紧凑保边亮度降噪 / 13×13 强力色度降噪 → 64×48 LTM（`0.16`）+ 电影高光滚落（`knee=0.78`）+ 细节微对比 + Coring USM 锐化。实测后摄锐度 `sharp_p95` 从 `4.89` 提升至 **`10.30`**（`2.1×`），色彩中性无偏。
   - **原生 3A 与中心加权 5×5 CDAF（`J716fAutofocus` + `Agc` + `Awb`）**：50 Hz 抗频闪 + 30fps 优先曝光 + 单机 EEPROM Golden AWB + 普朗克轨迹置信度抑偏；后置 VCM 对焦采用 **5×5 中心高权重梯度评分**（中心格权重 `65` vs 边缘 `6..8`，彻底杜绝边缘亮屏幕抢焦）+ 精确卷帘快门 2 帧沉降与局部爬坡锁焦。
3. **Ubuntu 官方「相机」（GNOME Snapshot `46.2`）高码率录像修复与 PipeWire `1.4.11` 桌面整合**：
   - **录像模糊根因修复（`scripts/rootfs/camera/GstVP8Enc.prs` → `/usr/share/gstreamer-1.0/presets/GstVP8Enc.prs`）**：GNOME Snapshot（`aperture` → `camerabin`）录制 WebM 时请求 `video/x-vp8` 预设 `"Profile Realtime"`，原系统未配置目标码率导致 `vp8enc` 默认回落至 **`256 kbps`（总码率 ~1.2 Mbps）** 产生严重马赛克糊化；同时实测硬件 `v4l2vp8enc` 暴露的 960 个离散帧率会撑爆 `pipewiresrc` 的 SPA 格式 Pod 缓冲区。通过部署 12 Mbps VBR 多线程 `GstVP8Enc.prs`（`target-bitrate=12000000`, `cpu-used=12`, `threads=6`, `token-partitions=2`, `min/max-quantizer=6/36`），无需改动任何系统二进制即让官方「相机」录出清晰无块状伪影的 `1440×1080` WebM 视频（实测 VBR `6.2–7.5 Mbps`、高运动自动上探 `12 Mbps`，静态/视频画面几乎无差异，解码与内核零错误）。
   - 配套 `pipewire-1.4.11-spa-libcamera-fov.patch`、`51-j716f-disable-raw-camss.lua` 与 `10-j716f-camera.conf`，实测官方 `/usr/bin/snapshot` Wayland 正常启动且 **30/30 次前后极速连切零重启零错误（340–392 ms/次）**。
4. **6 GiB LPDDR5 内存与开发并发优化（`scripts/rootfs/memory/`）**：
   - `/dev/zram0` 扩容至 `4.5 GiB zstd`（`prio=100`）+ `99-j716f-zram.conf`（`swappiness=150`, `page-cluster=0`）、`earlyoom` 守护桌面/代理、`Chrome Memory Saver` 托管策略（15 分钟释放闲置标签）与 `/etc/profile.d/j716f-dev-mem.sh`（`NODE_OPTIONS=--max-old-space-size=2048`、`MAKEFLAGS=-j4`）。
   - 提供零触碰 `boot_a`/UFS 的双系统切换脚本 `scripts/switch-os.ps1` 与 Ubuntu 一键切槽命令 `/usr/local/sbin/j716f-switch-slot`（集成至顶栏控制中心）。

### 4.11 P7 全链路能效、声学、双刷新率与霍尔磁吸盖深度打磨（2026-12-27 已验证 ✅）

1. **Wave 1 — 后台内存瘦身 + 真实电源模式 DVFS + 原生 Wayland（`scripts/rootfs/power/`）**：
   - 停用 `gnome-software` 自启（`~/.config/autostart/org.gnome.Software.desktop` `Hidden=true`），屏蔽 `fwupd.service` / `fwupd-refresh.timer` 与 `tracker-miner-fs-3.service`，整机桌面可用内存提升至 **`3.80 GiB`**（已用 `1.77 GiB`，`0 MiB` Swap）。
   - 安装 `power-profiles-daemon` 并部署 `j716f-power-profile-hook` + `j716f-power-profile-hook.service`，监听 D-Bus 实时联动 Kryo 585 三簇 CPU 频率与 Adreno 650 GPU 频点（`power-saver`: `1.52/1.67/1.75 GHz`, GPU `400 MHz` ↔ `balanced`: `1.80/2.42/3.19 GHz`, GPU `670 MHz`）。
   - 部署 `/etc/environment.d/90-j716f-wayland.conf`（`ELECTRON_OZONE_PLATFORM_HINT=auto`, `MOZ_ENABLE_WAYLAND=1`, `QT_QPA_PLATFORM=wayland;xcb`）与 Chrome 原生 Wayland + IBus IME 桌面入口（`--ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3`）。
2. **Wave 2 — PipeWire 四扬声器声学 EQ + 双麦 WebRTC 降噪/回声消除（`scripts/rootfs/audio/`）**：
   - `20-j716f-speaker-eq.conf`：5 段 biquad 声学调音 + `-2.1 dB` 削峰裕量（`内置四扬声器（声学调音 EQ）`, priority `1500`），严格绑定机身 `alsa_output.platform-sound.HiFi__hw_L2021_0__sink`（外接蓝牙/USB 音频自动旁路）。
   - `21-j716f-mic-aec.conf`：基于 `libspa-aec-webrtc` 的双麦降噪与声学回声消除（`内置双麦（WebRTC 降噪 / 回声消除）`, priority `2200`）。
3. **Wave 3 — P7 内核升级（`out/known-good/p7-power-polish-boot.img`, `38.46 MiB`）**：
   - **RM692E6 `90 Hz ↔ 60 Hz` 双刷新率（`patches/0014-drm-panel-rm692e6-dual-refresh-60hz-90hz.patch`）**：60 Hz 模式通过延展 VFP（`20 → 836`, `vtotal = 2448`）保持与 90 Hz 完全一致的像素时钟 `400,101 kHz`（`dsi0vco_clk` 全程锁定 `1,200,302,929 Hz`），搭配 `live_fdt.dts` 原厂 DCS (`fe 40 → bd 01/05 → fe 00`)，实测 Mutter 在线切换硬件 TE 帧率 **`89.59 Hz ↔ 59.69 Hz ↔ 89.59 Hz`**、零 PLL 重锁、零 `dmesg` 报错。
   - **霍尔磁吸保护盖传感器（`ROHM BU52053NVX`, `TLMM GPIO 121`）**：核验原厂 `kona_bu52053nvx_0.json`（`dri_irq_num=121, irq_pull_type=0`），在 DTS `gpio_keys` 注册 `switch-hall-lid`（`EV_SW / SW_LID`, `GPIO_ACTIVE_LOW`, `wakeup-source`, `debounce-interval = <30>`）；实机合盖触发 `systemd-logind: Lid closed → Suspending`，开盖即刻唤醒。
   - **PCIe ASPM L1.1/L1.2 + 内置 TCP `BBR + FQ`**：`configs/j716f_bringup.fragment` 启用 `CONFIG_PCIEASPM_POWER_SUPERSAVE=y`、`CONFIG_TCP_CONG_BBR=y`、`CONFIG_DEFAULT_BBR=y`、`CONFIG_NET_SCH_FQ=y`；实测 PCIe0 Root Port 与 QCA6390 两端均开启 `PCI-PM_L1.2+ L1.1+ ASPM_L1.2+ L1.1+` 且 Wi-Fi 0 丢包，`bbr` + `fq` 默认生效。
   - **SM8250 硬件深睡阻塞排查与修复（`patches/0015-sm8250-deep-sleep-power-optimizations.patch` + `99-j716f-power.rules` + `j716f-slpi-sleep`）**：
     - 禁用闲置 QCE（`&crypto { status = "disabled"; }`）；
     - 修复 `ufs-qcom.c` `ufs_qcom_enable_lane_clks()` 缺少 `is_lane_clks_enabled` 判重导致 UFS 全部时钟及 `RPMH_CXO_CLK` 泄漏至 `count=5` 的上游 Bug，配合 `rpm_lvl=5, spm_lvl=5` 实现闲置时钟归零；
     - 为 `camcc-sm8250.c` 补齐 runtime PM 并将 `cam_cc_gdsc_clk` 由 `CLK_IS_CRITICAL` 改为探针期硬件使能（对齐 `videocc`/`dispcc`），彻底消除常驻 `MMCX=64` 与 `bi_tcxo` 投票（实测前后摄 30fps 正常且关摄后归零 `suspended 0`）；
     - `lpass-{va,tx}-macro.c` 与 `pinctrl-lpass-lpi` 在休眠时释放 `LPASS_HW_MACRO` / `LPASS_HW_DCODEC` APR 时钟投票；
     - `dwc3-qcom-legacy.c` 仅在 `USB_ROLE_DEVICE` 置位 QSCRATCH VBUS 覆盖（`USB_ROLE_NONE` 清零；注：`99-j716f-power.rules` 保持父设备 `a6f8800.usb` `power/control=on` 以避开 `dwc3_qcom_pm_resume` 未置父活跃引发的 `-EBUSY`）；
     - `/lib/systemd/system-sleep/j716f-slpi-sleep` 休眠前暂停 `iio-sensor-proxy`、唤醒后异步恢复，实测 60s `s2idle` 内 **`SLPI / SLPI_ISLAND` 硬件岛睡覆盖 56.9s（95%）**、`APSS cluster_sleep_0` 实测 `7,897` 次（`84.0s`）、DDR 恢复下探 `547 MHz / 768 MHz`（`CXSD/AOSD` 计数受上游 `pcie-qcom` 保持 QCA6390 L1.2 时钟及 ADSP APR 常驻约束仍为 0）。

### 4.12 P8 顶栏控制中心、系统瘦身加固与内核清理（`patches/0016`）

1. **内核审计修复（`patches/0016-sm8250-p8-audit-es7210-lpass-dwc3-typec.patch` + DTS/Kconfig）**：
   - 清理 `es7210.c` 遗留的 `DIAGNOSTIC forced BIAS_ON`（彻底消除开机 `soc_probe_component` `WARNING:` 栈回溯与 Runtime PM 下溢），并将 ADC 时钟/功耗门控移出原子 `.trigger()` 放入可睡眠 `.mute_stream()`；
   - 修复 `dwc3-qcom-legacy.c` `dwc3_qcom_pm_resume()` 同步 Runtime PM 状态，解除 `a6f8800.usb` `power/control=on` 兜底限制，允许拔线时自动关闭 `usb30_prim_gdsc`；
   - `qcom_pmic_typec_port.c` 为 `PMIC_TYPEC_VBUS_IRQ` 启用 `enable_irq_wake`，支持 `s2idle` 插线即唤醒；
   - 为 `pinctrl-lpass-lpi` 补全 Runtime PM（1s autosuspend），并在 `lpass-{va,tx}-macro` 探针末尾调用 `pm_runtime_idle()` + 保护 `fsgen` 门控，释放全部闲置 LPASS 时钟以推进 ADSP 深睡；
   - DTS 禁用生产无用 `uart12`（释放 `cx` genpd）并补齐 PM8009 `vdd-l1/l3/l4` 父级稳压器；Kconfig 裁剪 `SATA/ATA`、`CORESIGHT`、`MEMTEST`、`CROS_PCHG`、`VIDEO_QCOM_IRIS`、`BATTERY_QCOM_BATTMGR` 并启用 `ufw/nftables` 模块，`boot-p8.img` 缩至 **`38.01 MiB`**。
2. **原生控制中心、安全加固与统一安装链**：
   - `scripts/install-rootfs-overlays.sh` + `scripts/sync-rootfs.ps1` 统一管理全部 `scripts/rootfs/` 覆盖件（含 `controlCenter.js`/`telemetry.js` 顶栏网速与控制中心、`j716f-switch-slot`、`00-j716f-hidpi` 5 分钟息屏、`10-j716f-journald.conf` 50 MB 日志限容与 `10-j716f-ssh.conf` 仅公钥认证）。

### 4.13 P9 待机深睡全链路大修与唤醒防连击（`patches/0017`, `out/known-good/p9-deep-sleep-boot.img`）

1. **内核深睡与体验补丁（`patches/0017-sm8250-p9-deep-sleep-cxsd-pcie-dw9768.patch`）**：
   - **PCIe0 + QCA6390 D3cold（`pcie-qcom.c`, `pci-pwrctrl*`）**：休眠期完整断电 `pcie_0_gdsc` 与 QCA6390 PMU 供电轨，唤醒 `0.7–0.9s` 无损重建 PCIe Gen2 x1 链路与 Wi-Fi 6 连接；
   - **UFS PHY Runtime PM（`phy-qcom-qmp-ufs.c`）**：释放闲置 `ufs_phy_gdsc` / `ufs_card_gdsc`（均 `off-0`）；
   - **后摄对焦马达按需供电（`dw9768.c`）**：启用 autosuspend，非拍照期间 `suspended (active_ms=0)` 彻底关闭 `vreg_l7c/l7f`；
   - **DSI PHY `MMCX=64` 泄漏修复（`dsi_phy.{h,c}`）**：允许 `af00000.clock-controller` 息屏后挂起，`MMCX` 归零 `off-0`；
   - **SM8250 ADSP `PRI_MI2S_IBIT` 泄漏修复（`sound/soc/qcom/sm8250.c`）与 Q6AFE `0x100f6` 处理（`q6afe.c`）**：消除 ADSP 常驻时钟投票（实现 ADSP 100% 连续深睡）并清零 `Unknown cmd 0x100f6` 日志报错；
   - **I2C-HID 唤醒按键防连击（`i2c-hid-core.c`）**：根治空格唤醒锁屏时向密码框灌入连续空格的问题。
2. **DTS / 启动参数 / 休眠钩子联动**：
   - `dts/sm8250-lenovo-j716f.dts` 将 `cpu0..cpu7` 的 DDR 互连覆写为 `QCOM_ICC_TAG_ACTIVE_ONLY`，`pack-boot-p1.sh` 追加 `fw_devlink.sync_state=timeout`（61 项 `state_synced` 全部为 `1`，`devices_deferred=0`），休眠期 DDR 100% 降至 `300 MHz`；
   - `j716f-slpi-sleep`、`99-j716f-power.rules` 与 `j716f-usb-gadget.sh` 联动实现 SLPI 100% 连续深睡、空闲蓝牙软阻断以释放 `998000.serial` (`CX`/`QUP0`)、合盖禁键盘误唤醒及拔线 USB3 + 双 PHY 自动 `suspended`（`usb30_prim_gdsc=off-0`）。
3. **实机验证与 `CXSD/AOSD` 硅级排障记录**：
   - **5.80 小时（`20,882 s`）真实拔线长待机实测**：电量 `86% → 82%`（`6,573 → 6,256 mAh`, `-317 mAh`），平均电流由优化前 **`-115 mA`（`~0.49 W`）** 降至 **`-54.6 mA`（`0.227 W`，降幅 53%）**，折合 8h 约 `5.8%` / 9h 约 `6.5%` / 满电理论待机 **`~5.7 天`**；全程 **`0` 次中途误唤醒**（`SUSPEND_FAIL=0`），ADSP 深睡率 **`100.0%`**（`+20,882 s`）、SLPI 深睡率 **`99.95%`**（`+20,845 s`）、DDR `300 MHz` 驻留 **`99.9%`**（`+20,839 s`）、PCIe0 D3cold 仅 `0.84 s` 恢复、`WARNINGS=0`；
   - 经临时诊断探针证实 Linux APPS DRV-2 侧已 100% 干净（8 核进入 `0x4100c244`、`SLEEP TCS2` 全零投票、全 29 个未触达 BCM 与 3 个 ARC 清零、`disp_rsc` 全空、`ADSP`/`SLPI` 离线实测、`AOSS QMP` `prevent_*=0`），`qcom_stats/{cxsd,aosd,ddr}` 仍为 `0` 属闭源 AOP/TZ 对主线未接管专有子系统（如 `IPA`/`SPSS`/`sde_rsc`）的硬件门控约束。

### 4.14 P10 BH201 microSD 休眠掉盘根治、板级断电收口与 `CXSD/AOSD` 最终硅级定案（`patches/0018`, `out/known-good/p10-mmc-standby-boot.img`）

1. **`CXSD / AOSD / DDR-LPM` 最终硅级定案**：
   - 通过 `CPU_PM_EXIT` 最深 `s2idle` 瞬间探针实锤 `apps_rsc` 全部 8 路 ARC（`cx/mx/mmcx/lcx/lmx/ebi/gfx/xo.lvl`）与 `SLEEP TCS2` 全部归零，且查清休眠期仅余 10 路外设/基础 VRM 电源轨在线（`QCA6390`、`microSD`、`UFS`、OLED、相机均已彻底 `0x00` 关断）；
   - 从 LineageOS SM8250 完整移植 `sde_rsc_hw_v3` 序列器微码与 PDC 握手并在临时内核模块中实测成功进入 `disp_rsc` Mode-2 PDC 休眠（`PWR_CTRL=0x00001000, PC=0x2e`）并无损退出、彻底 `unbind` `a6f8800.usb`、并修复主线 `qcom_aoss.c` 的 QMP JSON 拼写错误（`res: sleep, val: %s`），实测 `cxsd/aosd/ddr_lpm` 仍全为 `0`，与全球全部公开 SM8250 主线设备一致，彻底确认剩余门控位于闭源 AOP/TZ 固件。
2. **P0 稳定性根治：BayHub BH201 + 三星 `ED2S5` 连续休眠掉盘**：
   - 多轮 `s2idle` 压测在纯 `v1.1.0` 第 5 轮 100% 复现根目录 `/dev/mmcblk0p2` `Input/output error`；通过纯 RAM 驻留 `/dev/kmsg` 服务捕获原始报错 `mmc0: Card stuck being busy! __mmc_poll_for_busy`（`ACMD41` 2 秒超时 `-110`）→ `card 59b4 removed`，321 ms 后 `mmc_rescan` 再次上电即恢复全速 `SDR104 202 MHz`；
   - **双重修复**：DTS 中 `vreg_sdcard_bh201` 加固 `startup-delay-us = <25000>`、`off-on-delay-us = <50000>`；`patches/0018` 在 `drivers/mmc/core/sd.c` `_mmc_sd_resume()` 中为瞬态超时增加最多 3 次 `50 ms` 断电重上电重试。实机 **15/15 连续 `s2idle` + `fsync` 压测 0 错误、0 重试、0 掉盘**。
3. **板级外设断电收口与系统修复（`patches/0018` + DTS + GDM）**：
   - **Goodix `GT738x`（`goodix.c` + DTS）**：移除 `vreg_l13a_3p0` `regulator-always-on`，休眠切 sleep pinctrl 并关断 `L13A / L1C / L14A` 及上级 `1.9V Buck S5A`，唤醒干净重上电并 Reset 恢复；
   - **`NB7VPQ904M`（`nb7vpq904m.c`）**：拔线（`TYPEC_ORIENTATION_NONE`）及 `s2idle` 时自动清除 `GEN_DEV_SET_CHIP_EN`（`0x00`），插线/唤醒自动恢复；
   - **`ES7210`（`es7210.c`）**：空闲/静音时连同 `MIC12/34` 偏置（`0x41/0x42`）、`MIC1..4` 供电（`0x47..0x4a`）与 `ADC12/34`（`0x4b/0x4c`）一并关断（`0x00`）；
   - **PMIC & AOSS**：`vreg_s4a_1p8` / `vreg_s5a_1p9` 切换 `RPMH_REGULATOR_MODE_AUTO`，`vreg_l5c_1p8` 切换 `RPMH_REGULATOR_MODE_LPM`；修复 `qcom_aoss.c` `prevent_aoss_sleep` QMP JSON 拼写错误；
   - **GDM 关闭自动登录**：`/etc/gdm3/custom.conf` 置 `AutomaticLoginEnable=false`；
   - **300 秒短测与 11.16 小时真实合盖过夜实测**：304s 短测 `-47.0 mA / 0.194 W`；随后真实合盖过夜（`23:24:50 → 10:21:38` 单段连续深睡 `39,408 s`，`0` 误唤醒，累计 `18/18` 次 `s2idle` `mmc0` 全部错误计数为 `0`），电量由 `5,843 mAh` (`77.3%`) 降至 `5,389 mAh` (`71.3%`，总耗 `-454 mAh`，含 13 分钟亮屏体验上限 **`-40.7 mA / 0.165 W`**；扣除亮屏后**纯休眠 `~35–37 mA / ~0.15 W`**，ADSP `99.96%`、SLPI `100%`、DDR `100%` `300 MHz`），较初始基线总降幅约 **68%**，折合 8h 约 `3.8%` / 满电理论待机约 **`8.5 天`**。
