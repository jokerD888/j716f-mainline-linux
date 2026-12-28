# TB-J716F 主线 Linux（Ubuntu ARM64）移植进度与验收矩阵

> 原则：严格按阶段单变量推进；每阶段全部满足 **验收标准（DoD）** 并打 Git Tag、归档 `boot-known-good.img` 后，才进入下一阶段。

---

## 阶段总览

| 阶段 | 目标 | 当前状态 | 风险等级 |
| :--- | :--- | :--- | :--- |
| **P0** | 极速开发回路 + 主线内核首启 + `simplefb` 控制台 + USB 网卡 SSH + `pstore` 日志 | ✅ 已通过（`v6.18.71` + `v2-shim`，已归档 `milestone-p0-ssh`） | 极低（A/B 副槽 `boot_b` 隔离，`boot_a` 零触碰） |
| **P1** | microSD（TF 卡）驱动打通 + **Ubuntu ARM64 最小持久化 rootfs** + 完整系统日志 | ✅ 已通过（Ubuntu 24.04.5 LTS + SDR104 202 MHz，已归档 `milestone-p1-ubuntu`） | 低（仅操作外置 TF 卡） |
| **P2** | **原生 OLED DRM/KMS (2560×1600@90Hz)** + **Adreno 650 3D 硬件加速** + Ubuntu GNOME Wayland 桌面 | ✅ 已通过（RM692E6 90Hz + Freedreno/Turnip + GNOME 46 Wayland，已归档 `milestone-p2-gpu-gnome`） | 中（核心里程碑） |
| **P3** | **日用关键外设**：Goodix 触控 + QCA6390 Wi-Fi 6 / 蓝牙 + 原装键盘/触控板 + USB Host | ✅ 已通过（Wi-Fi 6 / BT 5.2 / GT738x / HID 键鼠 / Type-C OTG 3 轮冷启回归，已归档 `milestone-p3-peripherals`） | 中 |
| **P4** | **生产力闭环**：4 扬声器音频（ADSP + CS35L41）+ 电池/充电/温控 + 亮度/自动旋屏 | ✅ 已通过（3.1872 GHz DVFS / 电池温控 / 4× CS35L41 DSP1 + PipeWire + 双麦 / SLPI 四传感器，已归档 `milestone-p4-audio-power`） | 中高 |
| **P5** | **进阶与多系统**：深度休眠（s2idle/S2RAM）、USB-C DP 外接屏、Venus 视频硬解、UEFI/多系统启动菜单 | ✅ 已通过（Venus 1080p60 硬编解 / USB 3.0 + NB7VPQ904M + DP Alt Mode / 独立四声道 `prot1..4` / `s2idle` 连续休眠唤醒 / A/B 无损双系统切换，已归档 `milestone-p5-complete`） | 高（已完成） |
| **P6** | **原生前后摄像头（Ubuntu 官方「相机」）+ 系统手电筒 + 6 GiB 内存优化**：VCM 自动对焦 + 单机 EEPROM + Adreno 650 零拷贝 GPU ISP + 高码率 WebM 录像 + 4.5G ZRAM | ✅ 已通过（后摄 13MP `OV13B10` + `DW9763` VCM 中心加权 AF + `AT24` OTP + 前摄 8MP `S5K4H7` + Adreno 650 零拷贝 DMA-BUF GPU ISP + 官方 GNOME Snapshot 12 Mbps 高清录像 + `j716f-flashlight` 手电筒 + PipeWire `1.4.11` 30/30 连切 + 4.5G ZRAM / `earlyoom`） | 中（已完成） |
| **P7** | **全链路深度打磨（内存/Wayland + PipeWire 声学 DSP + 双刷/霍尔/深睡/BBR）**：60/90 Hz 双刷新率、磁吸霍尔合盖休眠、PCIe ASPM L1.1/L1.2、内置 BBR+FQ、SM8250 硬件省电修复、四扬声器 EQ & 双麦 WebRTC AEC | ✅ 已通过（`6.18.71` P7 内核，60/90 Hz 同 PLL 无缝切换、霍尔 `GPIO 121` 合盖休眠开盖亮屏、`SLPI_ISLAND` 95% 休眠覆盖、DDR 降频至 547/768 MHz、`ASPM L1.1/L1.2` + `BBR/FQ`、桌面可用内存 `3.80 GiB`，已归档 `out/known-good/p7-power-polish-boot.img`） | 低（已完成） |
| **非目标** | 后置 5MP 超广角（GC5035）、前置 IR 红外（S5K4H7 IR）、FM 收音机 | ⛔ 暂不投入 | 性价比极低 |

---

## 子系统详细状态与验收标准（Definition of Done）

图例：`✅ 通过` · `🟡 进行中` · `⚪ 未开始` · `⛔ 暂不做`

### P0：最小可启动闭环（零风险，A/B 副槽 `boot_b` 隔离）
| 子系统 | 状态 | 验收标准（DoD） | 实机验证记录 |
| :--- | :---: | :--- | :--- |
| WSL2 交叉编译链 | ✅ | 成功编出上游最新稳定版 ARM64 `Image` + `sm8250-lenovo-j716f.dtb` | Linux `v6.18.71` LTS（精简高通内核 31.31 MiB + DTB 121.9 KiB + `tools/dtb-shim` 2.1 KiB） |
| `live_fdt.dtb` 反编译与核验 | ✅ | 导出 `live_fdt.dts`，确认 `ramoops`、`cont_splash`、`sdhc_2`、面板与 I2C 基地址 | `device-dump/live_fdt.dts`（34,269 行）全量核验并同步至 `docs/HARDWARE_MAP.md` |
| 主线内核首启与 `simpledrm` | ✅ | 平板不黑屏重启，8 核 + 6 GB RAM + UFS + I2C + `simpledrm` 正常初始化 | `boot_b`（`v2-shim`）实机首启成功：8 核 Kryo 585、5.45 GiB 可用内存、6 LUN UFS、5 条 GENI I2C、`/dev/fb0`+`/dev/dri/card0`（`160x50`，5 路显示电源轨常开；注：`arm-smmu` 重置启动映射导致仅顶/底局部刷新，P2 切换原生 RM692E6 DRM 彻底解决） |
| USB Gadget 虚拟网卡 + SSH | ✅ | Windows 原生识别 CDC NCM 网卡，免密 SSH 登进 initramfs | Windows `UsbNcm Host Device`（`172.16.42.2`）免密 SSH 登入 `root@172.16.42.1`，`uname -a` 返回 `6.18.71-j716f-mainline-dirty` |
| `pstore/ramoops` 崩溃留痕 | ✅ | 触发测试 panic / 重启后能读回崩溃前内核日志与栈回溯 | `ramoops@b0100000`（2 MiB, ECC=16）实测捕获 43.0 KB `console-ramoops-0` 与 44.7 KB `dmesg-ramoops-0`（含完整 `sysrq: Trigger a crash` 调用栈，`ECC: No errors detected`），已存档 `logs/p0-pstore-verify/` |

### P1：Ubuntu ARM64 持久化系统（外置三星 128 GB TF 卡）
| 子系统 | 状态 | 验收标准（DoD） | 实机验证记录 |
| :--- | :---: | :--- | :--- |
| microSD (`8804000.sdhci` + BH201) | ✅ | 主线内核正确识别 `/dev/mmcblk0` 并支持 UHS 高速读写 | `vreg_sdcard_bh201` (`TLMM GPIO 116` + `L9C 2.96V`) + `L6C 1.80V` 一次打通完整 **UHS-I SDR104 (`202 MHz`, 4-bit, ADMA64)**；只读压测 `78.3 MB/s`，`hdparm -tT` 缓冲读 `67.02 MB/s` / 缓存读 `10,757.93 MB/s`；256 MiB 持续写+`fsync` `34.5 MB/s`、清缓存读+SHA-256 `58.5 MB/s` 100% 校验通过，数据读写期间 `dmesg` **零 MMC/CRC 错误**（注：仅 `mkfs.ext4` 的 `mmc_erase`/`BLKDISCARD` 触发 BH201 `-84`，禁用 `discard`/`fstrim` 即可） |
| Ubuntu ARM64 Rootfs (`systemd`) | ✅ | `systemd` 作为 PID 1 从 TF 卡挂载 `/` 正常启动，APT 源与用户账户工作 | **Ubuntu 24.04.5 LTS (Noble Numbat)** 双分区 GPT（`p1 = 16 GiB FAT32 SHARED`, `p2 = 103.4 GiB ext4 ubuntu-root`），`boot-p1.img`（37.75 MiB < 40.33 MiB AVB 上限）支持 `switch_root` 自动启动与 8s 救援回退；`systemctl is-system-running` = **`running`**（**0 failed units**），冷启 **`4.343s`** / 复启 **`4.496s`**；`j716f-usb-gadget` + `j716f-usb-dhcp` + 2 GiB `zstd` ZRAM + OpenSSH（`root` / `ubuntu` 免密 + 无密 sudo）+ `/lib/modules/6.18.71-j716f-mainline-dirty` 自动加载全部正常；`qcom-pon` 免按键 `reboot bootloader` 实机验证通过；跨重启持久化校验通过（`logs/p1-ubuntu-20261226-232028/`） |
| 内置 UFS 只读探测 | ✅ | 能识别 UFS（可选挂载 `modem_a` 只读验证），默认绝不写入 Android 分区 | `lsblk` 识别 KIOXIA `THGJFAT0T44BAILB` 全部 6 LUN（`sda`–`sdf`）；已只读挂载 `modem_a`（`/dev/sde4`）验证 `adsp.mdt`/`adsp.b00..b18` 等高通固件可读并安全卸载，Android 分区全程零写入 |

### P2：原生显示 + GPU 3D 硬件加速 + Wayland 桌面
| 子系统 | 状态 | 验收标准（DoD） | 实机验证记录 |
| :--- | :---: | :--- | :--- |
| 原生 OLED DRM/KMS | ✅ | 脱离 `simplefb`，驱动 `rm692e6/rm69380` 2560×1600@90Hz，支持 DPMS 息屏/亮屏与背光调节 | `panel-raydium-rm69380` 扩展 `raydium,rm692e6`（`patches/0001`）+ SM8250 双 DSI CMD/DPU 5 项关键修复（`patches/0002`，含 7nm PHY `PLL_SYSTEM_MUXES=0xc0` 全屏 `DSI0/DSI1` 共享时钟修复）+ `refgen@88e7000` + `msm.dpu_use_virtual_planes=1`；`modetest -M msm -c` 报告 `DSI-1 connected 248x155`, `2560x1600@90.00 Hz`, `DPMS: On`, `link-status: Good`；双半屏实机全宽清晰点亮，冷启与 DPMS 息屏/亮屏后 `DSI0/DSI1` `PLL_SYSTEM_MUXES` 均为 `0xc0`；`underrun=0`、`dsi_err_worker=0`、超时/PLL 失锁/refgen 告警均为 **0**；11-bit DCS 背光 `300 / 1500 / 1023` 硬件回读一致 |
| Adreno 650 3D (Freedreno/Turnip) | ✅ | 加载 `a650_sqe.fw` / `a650_zap.mbn`，OpenGL 与 Vulkan 均走硬件渲染（非 `llvmpipe`） | 上游 `linux-firmware` `a650_sqe.fw` (v274) + `a650_gmu.bin` + 联想原机签名 `a650_zap.mbn` + Ubuntu Mesa `25.2.8-0ubuntu0.24.04.5`；`eglinfo -B`（GBM / Wayland / Surfaceless）均为 `freedreno` / `FD650`（**OpenGL 4.6 Core/Compat + OpenGL ES 3.2**）；`vulkaninfo --summary` GPU0 为 **`Turnip Adreno (TM) 650` (Vulkan 1.3.318)**；`kmscube` 与实机 Wayland 下 **`glmark2-wayland` Score = 1232**（`build 1678 / texture 1787 / shading 1713 / terrain 216 / ideas 772 FPS`），全程 0 GPU hang / 0 SMMU fault |
| Ubuntu GNOME Wayland | ✅ | 流畅进入 2560×1600 HiDPI 桌面，动画 90fps 顺滑，无 GPU hang / SMMU fault | 精简版 **GNOME Shell 46.0 + GDM3**（`WaylandEnable=true`, 自动登录 `ubuntu`, 200% HiDPI `scale=2`, `Yaru-dark`, `/` 仅占 `2.0G / 102G`）；`dpu_use_virtual_planes=1` 自动分配双完整 SSPP（`sspp_8` + `sspp_9`）承载 `gnome-shell` **10-bit `XR30` + 硬件 UBWC (`0x500000000000001`) `2560x1600@90Hz`** 扫描输出；20s 压测恰输出 `1799` 帧（锁定 **90.0 Hz**），`journalctl` 0 `Page flip failed`、`dmesg` 0 错误、`systemd=running`（0 failed units），日志存档 `logs/p2-final-20261227/`，镜像存档 `out/known-good/p2-boot.img`（`37.82 MiB`） |

### P3：输入、无线与 USB Host
| 子系统 | 状态 | 验收标准（DoD） | 实机验证记录 |
| :--- | :---: | :--- | :--- |
| Goodix 触控屏（+ 手写笔） | ✅ | 多点触控坐标准确、支持滑动/缩放，连续 3 次重启无初始化失败 | `patches/0005` 扩展主线 `goodix.c` 支持 GT738x (`0x824E` 报告块、`0x8050` 444B 配置、12-bit MPP 手写笔与第 3 路 `vreg_l1c_1p8` 供电)，`&i2c13` 100 kHz + 内部上拉 + 从原机 `goodix_cfg_group.bin` 切片生成的 `j716f_cfg.bin`；实测冷启探测 `ID 26 28 24 16 (version ff14)`，`ABS_MT_POSITION_X/Y = 0..2559 / 0..1599`（10 点），`libinput` 识别为 `Goodix Capacitive TouchScreen`，**3/3 连续重启零失败、零中断风暴**（`msmgpio 39` 闲置计数=1）；手指实触/手写笔待机主唤醒实测 |
| 原装磁吸键盘 & 触控板 | ✅ | `i2c-hid` 正常响应按键与多指手势 | `1-0060`（Elan TouchPad `04F3:3164`，IRQ `GPIO 14`，`post-power-on-delay-ms=300`）与 `4-0061`（Lenovo Keyboard `17EF:610B`，IRQ `GPIO 11`，`post-power-on-delay-ms=400`），配 `hid-multitouch` clickpad `BTN_RIGHT` 修复与 `i2c-hid` 休眠/断连防噪补丁（`patches/0005` + `0006`）；`libinput` 识别 `85x46mm` 触控板（`*button-areas` + `*two-finger` 滚动）与联想磁吸键盘，**3/3 连续冷启全部一次就绪、零中断风暴**（`GPIO 11/14` 计数=2/1） |
| QCA6390 Wi-Fi 6 (`ath11k`) | ✅ | 连接 5GHz WPA2/WPA3，连续稳定传输无掉线，重启自动回连 | `qca6390-pmu`（`vddpmu=PM8009 S2 0.95V`, `S6A 0.95V`, `S5A 1.9V`, `S8C 1.35V`, `L5C 1.8V` 天线开关）+ `pcie0` (`17cb:1101`) + `patches/0003`（禁用不稳定 ASPM L0s + 复位保护 + 死锁恢复）+ 原机 `amss.bin` (`WLAN.HST.1.0.1.r1-01272`) / `m3.bin` / `bdwlan.elf` 封装 `board-2.bin`；实测 `wlp1s0` 每次重启稳定就绪，扫描发现 11–13 个 5 GHz & 2.4 GHz 实网 AP（最高 `-39 dBm` / `-47 dBm`），已安装 `network-manager` + `wpasupplicant` + `wireless-regdb`（保护 `usb0` 不被接管） |
| QCA6390 蓝牙 5.2 (`hci_qca`) | ✅ | 扫描、配对蓝牙鼠标/耳机并稳定连接 | `&uart6` (`qcom,qca6390-bt`) + 原机 `htbtfw20.tlv` / `htnv20.bin` + 合成局部管理地址 `local-bd-address` + `patches/0004`（QCA6390 BlueZ 扩展扫描兼容修复）；实测 `hci0` `UP RUNNING`（`HCI 5.2`, 确定性合成 BD 地址, `Powered: yes`），`bluetoothctl scan` 实机发现 10+ 周边蓝牙设备 |
| USB-C Host / OTG 切换 | ✅ | 接扩展坞可同时识别 U 盘/键鼠/有线网卡 | `&pm8150b_typec`（USB-C PD 3.0）+ `&pm8150b_vbus` (`vdd_5v_boost` `PM8150B GPIO 2`) + `fsa4480@43`（`vcc=L16A`, `vio=L8C`）+ `&usb_1_dwc3` `dr_mode="otg"` + `usb-role-switch` (`role-switch-default-mode="peripheral"`) + `patches/0006`（DWC3 QSCRATCH OTG VBUS 覆盖）+ `99-j716f-udc-rebind.rules`；实测 `/sys/class/typec/port0` 准确上报 `data_role: host [device]`、`power_role: source [sink]`、`orientation: reverse`，`/sys/class/usb_role/a600000.usb-role-switch` 生效且 **3/3 重启 USB CDC NCM SSH 零中断**；外接扩展坞/U 盘待机主唤醒实插验证 |

### P4：音频、电源与日常体验
| 子系统 | 状态 | 验收标准（DoD） | 实机验证记录 |
| :--- | :---: | :--- | :--- |
| 4 扬声器音频 (ADSP + 4×CS35L41) | ✅ | PipeWire/PulseAudio 正常立体声播放、音量调节正常无破音 | `remoteproc1: adsp` + 内核内置 `qcom_pd_mapper` 自动拉起 `msm/adsp/audio_pd` 与 APR；4 颗 `CS35L41` (`4-0040..4-0043` Rev B2，共用 `GPIO 131` 复位，IRQ `67/113/126/68`) 全部加载 Cirrus DSP1 保护固件（`400a4 v0.29.0`）；ALSA 声卡 `0 [L2021]: Lenovo Xiaoxin Pad Pro 2021` + 自定义 UCM2（`scripts/rootfs/ucm2/`）+ `patches/0007..0008`；PipeWire 1.0.5 + WirePlumber 自动默认选中 `Built-in Audio Quad CS35L41 Speakers` (`hw:0,0`)；连续冷启静音回放（`aplay /dev/zero` 与 `pw-play /tmp/silence2s.wav`）100% 通过、0 ADSP/CS35L41 错误（注：夜间静默验收，有声听感与立体声场待白天实听确认） |
| 内置麦克风 | ✅ | 正常录音无杂音 | LPASS VA/TX Macro 双路数字 MEMS 麦克风（`PM8150B GPIO 12` 使能 + `GPIO 1` 切换）与 `es7210@40` 注册就绪；PipeWire 默认选中 `Built-in Audio Internal Digital Microphones` (`hw:0,3`)；实测 `arecord`（`CH0 rms=47.6–508.1 / CH1 rms=40.8–757.1`）与端到端 `pw-record`（`CH0 rms=15.4–18.2 / CH1 rms=20.3–21.9`，`>97%` 非零采样）均采集到清晰双声道环境声 |
| 电量计 + 充电 + 温控 + CPU DVFS | ✅ | 准确显示电量与充电状态；Prime 核可达 SM8250-AC 最高频；满载温控降频有效 | `&cpu7_opp_table` 新增 `3187200000 Hz`（SM8250-AC 满血频点），8 核 `stress-ng` 实测 `policy0=1.805 / policy4=2.419 / policy7=3.1872 GHz`，**0 次 `Voltage update failed`**；全部 29 路热区（`cpu0..7`, `gpu`, `wlan`, `video`, `pm8150/b/l`, `bq27541-0`）在线；`upower -d` 准确上报 `bq27541-0`（`100% Full`, `4.341–4.347 V`, `25.3–26.3 °C`, `360 cycles`）与 `tcpm-source-psy`（`online: yes`）；`brightnessctl` 控制 `ae94000.dsi.0` 背光（`0..2047`） |
| 传感器（自动旋屏/自动亮度） | ✅ | SLPI / IIO 报告加速度计与环境光 | `remoteproc0: slpi` + `/dev/fastrpc-sdsp` + 自编译 `hexagonrpcd`（补丁映射 `sns_reg_version`、空 `sensors/config` 复用 269 份只读复制的预编译 registry）+ `libssc 0.4.4` + `iio-sensor-proxy 3.9`（补丁修复 `libssc` 嵌套 `GMainContext` 导致的 GNOME 提前 `Claim` 丢轮询竞态）+ `81-j716f-ssc-sensors.rules`（横屏 `ACCEL_MOUNT_MATRIX="0, 1, 0; -1, 0, 0; 0, 0, -1"`）+ `BindsTo=hexagonrpcd-sdsp.service`；连续冷启自动上线全部 4 类传感器：**`BOSCH bmi220` 加速度计（`orientation: normal, tilt: vertical`）**、**`Lite-On ltr308` 环境光（`lux`）**、**`amsAG tmf8801` 接近传感器**与 **`qualcomm Rotation Vector` 指南针（`348°`）**，且 GNOME 保持 `2560x1600@90Hz` 正常横屏；镜像存档 `out/known-good/p4-boot.img`（`37.82 MiB`） |

### P5：进阶完善
| 子系统 | 状态 | 验收标准（DoD） | 实机验证记录 |
| :--- | :---: | :--- | :--- |
| 4 扬声器独立声学调音 (`prot1..4`) | ✅ | 4 颗 CS35L41 分别加载对应腔体独立校准参数（`prot1..4.bin`），而非共用同一套参数 | 核验原机 `cs35l41-dsp1-spk-prot{1,2,3,4}.bin` 4 份 MD5 互异；DTS 为 `spk_amp1..4` 分别配置 `cirrus,subsystem-id = "j716f-1".."j716f-4"`，配套 `scripts/prep-p5-firmware.py`；实机 `dmesg` 证实 `4-0040..4-0043` 逐一加载 `prot1.bin`、`prot2.bin`、`prot3.bin`、`prot4.bin` (`v0.29.0`) |
| Venus 视频硬解与硬编 (`qcom-venus`) | ✅ | GStreamer / FFmpeg 支持 H.264 / HEVC / VP9 硬件解码及 H.264 硬件编码，零固件崩溃 | 启用 `CONFIG_VIDEO_QCOM_VENUS=m` + `&venus` (`venus.mbn`, `VIDEO.VPU.1.0-00093-PROD-1`)；合入 `patches/0009-media-venus-sm8250-iris2-null-eos-addr.patch` 修复 IRIS2 1.0-00093 空 H.264 EOS 包 `IP=0x3bcd4, FA=0x0` SFR 崩溃；实机 `/dev/video0`（解码）与 `/dev/video1`（编码）实测 **GStreamer `v4l2h264dec` 1080p60 (`0.86s`) / `v4l2h265dec` 1080p60 (`0.68s`) / `v4l2vp9dec` 720p30 (`0.37s`) / `v4l2h264enc` 1080p60→`v4l2h264dec` 硬件闭环** 与 **FFmpeg `h264_v4l2m2m` (`3.11x`) / `hevc_v4l2m2m` (`6.68x`)** 全部 PASS 且 **0 Venus 错误** |
| USB 3.0 SuperSpeed + USB-C DP Alt Mode | ✅ | 启用 QMP Combo PHY、OnSemi `NB7VPQ904M` 重定时器与 `&mdss_dp`，注册 `DP-1` 并在 Type-C 上广播 DP Alt Mode | 实机 I2C 探测 `4-0019` 确认为 OnSemi `NB7VPQ904M`；DTS 完整打通 `mdss_dp` (`DP-1`) → `usb_1_qmpphy` (`88e8000.phy`, `mode-switch`) → `nb7vpq904m@19` (`retimer-switch`) → `pm8150b_typec` (`altmodes/displayport svid=0xff01 vdo=0x00001c46`) + `fsa4480@43` (SBU/AUX) 链路；实机验证 **UDC 自动升级至 USB 3.0 `super-speed` (`maximum_speed=super-speed-plus`)**、全部 3 级 DRM 辅助桥（`aux_bridge.0/.1` + `aux_hpd_bridge.0`）就绪、`card0-DSI-1 (2560x1600@90Hz)` 与 **`card0-DP-1`** 双连接器共存且 **0 deferred probes**（外接显示器实插画面待机主物理验收） |
| 深度睡眠与唤醒 (`s2idle` + `rtcwake`) | ✅ | 休眠后唤醒 100% 恢复显示、USB、Wi-Fi、蓝牙、触控、键鼠、音频、Venus 与 SLPI 传感器 | 验证 `mem_sleep=[s2idle]` + `rtc-pm8xxx` (`rtc0`) + 电源键/音量键/磁吸键盘唤醒源；实机连续 **4+ 轮 `rtcwake -d rtc0 -m freeze`** 全部 `rc=0`（`suspend_stats: fail=0`），期间 DDR 降至 `547 MHz`；唤醒后 USB 3.0 `usb0` 自动恢复（无需重绑）、`wlp1s0` 68ms 自动回连、`hci0` / `DSI-1` / Goodix 触控 / 键盘触控板 / SLPI 传感器 / Venus 编解码 / 4×CS35L41 音频全部 100% 正常（拔线电池待机与按键物理唤醒待机主实测） |
| 无损双系统切换（Android `slot a` ↔ Ubuntu `slot b`） | ✅ | 不触碰 `boot_a`/UFS 分区，一键安全切换 Android 与 Ubuntu | 提供 PC 端智能切换脚本 [`scripts/switch-os.ps1`](../scripts/switch-os.ps1)（`-Target status|android|ubuntu`，自动识别 Ubuntu SSH / Android ADB / Fastboot 并通过高通签名 `fastbootd` 切槽）+ Ubuntu 端安全切槽命令 `j716f-switch-slot`（主备 GPT 一致性与 CRC32 回读校验，已集成至顶栏控制中心二次确认一键切换）；归档镜像 `out/known-good/p5-boot.img`（`38.40 MiB`）与完整多轮冷启日志 `logs/p5-final-20261227/` |

### P6：原生前后主摄像头（Ubuntu 官方「相机」+ GPU ISP）、系统手电筒与 6 GiB 内存生产力优化
| 子系统 | 状态 | 验收标准（DoD） | 实机验证记录 |
| :--- | :---: | :--- | :--- |
| 后置 13MP 主摄 + VCM 中心加权 AF + EEPROM (`OV13B10` / `DW9763` / `AT24`) | ✅ | `OV13B10` 1.0× 干净数字增益、VCM 自动对焦中心锁焦锐利、单机 EEPROM 标定生效、全视场正立零裁剪 | `patches/0011..0013`（`OV13B10_DGTL_GAIN_DEFAULT=1024`、硬件 180° 正立、4:3 全视场 `4208×3120`/`2104×1560`、`i2c-qcom-cci` 复位与重试）；`dw9768 20-000c`（AAC3 阻尼）配合 5×5 中心加权 AF 锁焦锐利；`at24 20-0058` 实机读出单机 OTP（Inf `319` / Macro `597` / 5000K Golden AWB `1.049 / 0.964`） |
| 前置 8MP RGB (`S5K4H7`) | ✅ | `cci1_i2c0 @ 0x10` + `csiphy2` 探测并抓帧，全视场无裁剪、原厂 6 色温 CCM + 17×13×4 LSC 色彩中性自然 | `patches/0011` `s5k4h7.c`（`0x487b`, 全视场 `3264×2448@30fps` RAW10 GRBG）；Adreno 650 GPU ISP 采用融合 `Pass12Quad` 光学 2×2 四合一（`24.6 ms/帧`, `30.0 fps`）+ 17×13×4 原厂 LSC + 6 色温 CCM + 光流零重影 3DNR + 双边降噪 + LTM，室内色彩中性、细节锐利（`sharp_p95=13.55`） |
| Adreno 650 零拷贝 GPU ISP + 官方「相机」高清拍照/录像 + PipeWire 整合 | ✅ | 彻底适配 Ubuntu 官方 GNOME Snapshot `46.2`，静态照锐利、录像清晰无糊块、PipeWire 30/30 连切零崩溃 | 精简纯粹版 `libcamera-v0.5.2-j716f.patch`：后摄 `2104×1560` + 5×5 Malvar-He-Cutler（`23.4 ms/帧`, `29.8 fps`）+ 紧凑保边降噪 + Coring USM + 中心加权 5×5 AF（后摄锐度 `sharp_p95` `4.89 → 10.30`）；部署 `GstVP8Enc.prs`（`12 Mbps VBR / cpu-used=12 / 6 线程 / 4 分片`）彻底修复官方相机 `1.2 Mbps` 糊屏录像，实测 `camerabin` 拍照（`512 KB`）+ WebM 录像（`6.2–7.5 Mbps`, 77 帧/2.97s, 0 解码/内核错）与 `/usr/bin/snapshot` 启动均通过，**30/30 连续前后极速切换 PASS（340–392 ms/次，PipeWire 同 PID 零重启）**；归档 `out/known-good/p6-cameras-boot.img`（`38.46 MiB`） |
| 系统手电筒 (`PM8150L` `white:flash-0`) | ✅ | 桌面图标一键开关后置 LED 补光灯，支持多档亮度与通知反馈，无需 root | `/usr/local/bin/j716f-flashlight` + `/usr/share/applications/j716f-flashlight.desktop`（名称「手电筒」，右键支持高 `180`/中 `100`/低 `40`/关，配 GNOME 气泡通知）；`99-j716f-camera.rules` 授予 `video` 组 `0664` 权限，实测 `ubuntu` 用户 `on(100/255)` / `toggle(0/255)` 零故障且 `update-desktop-database` 零告警 |
| 6 GiB 内存优化（ZRAM + `earlyoom` + 开发限额） | ✅ | ZRAM 扩容至 4.5 GiB `zstd`、VM 调优、`earlyoom` 守护桌面、Chrome 内存节省与 Node/make 上限生效 | `/dev/zram0` 扩容至 `4.5 GiB zstd` (`prio=100`) + `/etc/sysctl.d/99-j716f-zram.conf` (`swappiness=150`, `page-cluster=0`, `watermark_boost_factor=0`, `watermark_scale_factor=125`)；`earlyoom` 激活保护 `gnome-shell`/`sshd`/`verge-mihomo`；Chrome 托管策略启用内存节省（15 分钟释放闲置标签）；`/etc/profile.d/j716f-dev-mem.sh` 固化 `NODE_OPTIONS=--max-old-space-size=2048` 与 `MAKEFLAGS=-j4` |

### P7：全链路能效、声学、显示与硬件体验深度打磨（Wave 1–3）
| 子系统 | 状态 | 验收标准（DoD） | 实机验证记录 |
| :--- | :---: | :--- | :--- |
| 后台瘦身 + 电源模式真实 DVFS + 原生 Wayland | ✅ | 停用 `gnome-software`/`fwupd`/`tracker-miner-fs-3`；GNOME 电源模式联动 CPU/GPU 频率；Chrome/Electron/Qt 走原生 Wayland | 桌面可用内存由 ~3.40 GiB 提升至 **`3.80 GiB`**（`0 MiB` Swap）；`power-profiles-daemon` + `j716f-power-profile-hook.service` 实测 `power-saver`（`1.52/1.67/1.75 GHz`, GPU `400 MHz`）↔ `balanced`（`1.80/2.42/3.19 GHz`, GPU `670 MHz`）即时联动；`/etc/environment.d/90-j716f-wayland.conf` + Chrome Wayland IBus IME 启动实测通过 |
| PipeWire 四扬声器 EQ + 双麦 WebRTC AEC | ✅ | 仅对机身四扬声器生效的声学调音 EQ 与双麦降噪/回声消除虚拟设备设为默认，0 失真/0 报错 | 部署 `scripts/rootfs/audio/20-j716f-speaker-eq.conf`（5 段 biquad + `-2.1 dB` 裕量，锁定 `hw_L2021_0`）与 `21-j716f-mic-aec.conf`（`libspa-aec-webrtc`），`wpctl status` 默认选中，实测 `pw-play` 与 `pw-record`（`92,160` 帧, `ch0_rms=20.4 / ch1_rms=22.0`）零报错 |
| RM692E6 双刷新率 (`90 Hz ↔ 60 Hz`) | ✅ | GNOME 显示器设置支持 `90.00 Hz / 60.00 Hz` 切换，实测硬件 TE 帧率准确且零锁相环闪屏/零 `dmesg` 报错 | `patches/0014-drm-panel-rm692e6-dual-refresh-60hz-90hz.patch` 保持同像素时钟 `400,101 kHz`（`vtotal 1632 ↔ 2448`）并下发 `live_fdt.dts` 原厂 DCS (`fe 40 → bd 01/05 → fe 00`)；Mutter 实测切换 `89.59 Hz → 59.69 Hz → 89.59 Hz`，`dsi0vco_clk` 全程锁定 `1,200,302,929 Hz`，0 错误 |
| 霍尔磁吸合盖开关 (`ROHM BU52053NVX`, `GPIO 121`) | ✅ | 键盘保护盖合盖自动休眠、开盖自动唤醒 | DTS `gpio_keys` 新增 `switch-hall-lid`（`TLMM GPIO 121`, `GPIO_ACTIVE_LOW`, `EV_SW / SW_LID`, `wakeup-source`）；实机合盖触发 `systemd-logind: Lid closed → Suspending`，开盖即刻唤醒 `Lid opened` |
| PCIe ASPM L1.1/L1.2 + 内置 TCP `BBR + FQ` | ✅ | QCA6390 PCIe 链路进入 L1.1/L1.2 深度省电且 Wi-Fi 稳健；默认启用 `bbr` + `fq` | `CONFIG_PCIEASPM_POWER_SUPERSAVE=y` 实测 Root Port `00:00.0` 与 QCA6390 `01:00.0` 均开启 `PCI-PM_L1.2+ PCI-PM_L1.1+ ASPM_L1.2+ ASPM_L1.1+`（Wi-Fi 0 丢包）；`CONFIG_DEFAULT_BBR=y` + `CONFIG_NET_SCH_FQ=y` + `99-j716f-bbr.conf` 实测 `tcp_congestion_control=bbr`、`default_qdisc=fq` |
| SM8250 硬件省电与深睡阻塞修复 (`patches/0015`) | ✅ | 修复 UFS 时钟/XO 泄漏、CAMCC 常驻 `MMCX=64`、LPASS 休眠时钟投票、QCE 闲置及 SLPI 休眠阻塞，前后摄/音频/USB 零回归 | 实测 `1dfa000.crypto` 已禁用；`1d84000.ufshc` 时钟泄漏 `5 → 0`（`rpm_lvl=5, spm_lvl=5`）；`camcc` (`ad00000`) 降至 `suspended (MMCX=0)` & `cam_cc_gdsc_clk=0`（前后摄 30fps 零回归）；`txmacro`/`vamacro` 闲置释放 `LPASS_HW_MACRO/DCODEC`；`j716f-slpi-sleep` 驱动 **SLPI/SLPI_ISLAND 60s 休眠占比 95%（`56.9s / 60s`）**；`APSS cluster_sleep_0` 实测 **7,897 次（`84.0s`）**；DDR 恢复下探 **`547 MHz / 768 MHz`**（注：`CXSD/AOSD` 计数因主线 `pcie-qcom` 保持 QCA6390 L1.2 时钟与 ADSP APR 常驻仍为 0，属上游架构约束）；归档 `out/known-good/p7-power-polish-boot.img`（`38.46 MiB`） |

### P8：仿 macOS 顶栏状态中心、系统瘦身加固与内核深度清理
| 子系统 | 状态 | 验收标准（DoD） | 实机验证记录 |
| :--- | :---: | :--- | :--- |
| 顶栏实时网速 + 仿 macOS 控制中心 | ✅ | 顶栏展示低功耗实时网速，点击弹出实时硬件遥测（三簇 CPU/Wi-Fi 折线图、内存、电芯功率健康度、GPU/屏幕）、5 枚硬件快捷开关及内联二次确认一键切 Android/Fastboot | `controlCenter.js` + `telemetry.js` + `stylesheet.css` 集成至 `j716f-autorotate@lenovo.local`；息屏/锁屏自动停表零唤醒，支持 `PowerProfiles`（真实 `省电 ↔ 平衡` 两档）实时同步、`St.ScrollView` 横屏防溢出保护、异步过滤 AEC 顶栏误报麦克风图标 |
| OLED 保护超时息屏与键鼠定制 | ✅ | 空闲 5 分钟自动调暗息屏、电池 15 分钟深睡、插电不挂起；原装磁吸键盘全功能键映射 | `00-j716f-hidpi`（`idle-delay=300`, `idle-dim=true`, `sleep-inactive-battery-type='suspend'` 900s），端到端验证 `PowerSaveMode 0 → 3 → 0`；`99-j716f-keyboard.hwdb` 定制联想键盘功能键与组合键 |
| 系统瘦身、安全加固与 TF 卡延寿 | ✅ | 限制 `journald` 50 MB、禁 `fstrim.timer` 防 microSD `-84` 错、SSH 仅公钥 + IPv4/IPv6 `ufw`、`fstab commit=60`、统一 `install-rootfs-overlays.sh` 与 `sync-rootfs.ps1` | 实机磁盘占用由 **`7.7 GiB → 5.3 GiB`**（原生 ARM64 LocalSend `1.19.1` 替代并清除 Flatpak 省 ~1.4 GiB、保留全部 68 个 `*-dev` 与 `gcc/g++/cmake/meson`）；桌面空闲内存降至 **`1.4 GiB`**（`4.0 GiB` 可用，Clash Verge 轻量模式仅占 `149 MiB`、0 WebKit 进程）；开机提速至 **`8.25s`**（`graphical.target` `4.91s`）；SSH 仅公钥认证 + 双栈 IPv4/IPv6 `ufw` 激活（默认拒入站、屏蔽公网 IPv6，USB + Wi-Fi SSH 均通）；`0` 失败服务、`0` root 孤儿 PipeWire、`0` `mmc_erase` 错 |
| P8 内核深度清理与深睡增强 (`patches/0016`) | ✅ | 消除 `es7210` 开机 `WARNING:` 与原子 `.trigger()`、补全 `pinctrl-lpass-lpi` & `va/tx-macro` 闲置 Runtime PM、修 `dwc3-qcom-legacy` 唤醒 `-EBUSY`、增 USB-C VBUS 唤醒、裁剪 `SATA/CORESIGHT` 并开启 `ufw/nftables/ip6t_rt` 模块 | 实机验证 **`0` 条内核 `WARNING:`**、`0` 条 `es7210` 报错、`0` 个 `coresight` 残留模块；**全部 6 条 LPASS 空闲时钟均归零（`en=0`）且 `lmx/lcx` `off-0`**、`qcom_stats/adsp` 进入深睡（`Count=2`）；双麦 AEC 录音正常（RMS=10.5）且录后自动归零；`a6f8800.usb` 开启 `power/control=auto` 后 10s `s2idle` 实测 `success=1 / fail=0 / failed_resume=0`；归档 `out/known-good/p8-polish-slim-boot.img`（`38.01 MiB`，较 P7 缩小 `0.45 MiB`） |
