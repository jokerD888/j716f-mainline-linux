<div align="center">

# 联想小新 Pad Pro 2021 运行原生主线 Linux

**让骁龙 870 经典 OLED 平板，化身真正的 Linux ARM64 移动生产力主机**

在联想小新 Pad Pro 2021（`TB-J716F` / Snapdragon 870 / `SM8250-AC`）上直接运行上游主线 **Linux 6.18.71 LTS** 与 **Ubuntu 24.04.5 LTS（GNOME 46 Wayland）**。

不是 Termux、proot、容器或远程桌面：主线 Linux 内核直接驱动全部裸机硬件，**原厂 Android 分区零修改、零清数据，随时一键无损双系统切换**。

![Linux](https://img.shields.io/badge/Linux-6.18.71_LTS-FCC624?logo=linux&logoColor=black)
![Ubuntu](https://img.shields.io/badge/Ubuntu-24.04.5_LTS_ARM64-E95420?logo=ubuntu&logoColor=white)
![SoC](https://img.shields.io/badge/Snapdragon_870-SM8250--AC-3253DC)
![DualBoot](https://img.shields.io/badge/Dual--Boot-Zero--Touch_Android-2EA44F)
![License](https://img.shields.io/badge/License-GPL--2.0--only-blue)

[实机截图](#实机截图) · [核心亮点](#核心亮点) · [支持状态](#支持状态) · [核心技术突破](#核心技术突破) · [工作原理](#工作原理) · [快速开始](#快速开始) · [代码规模](#仓库结构与代码规模) · [常见问题](docs/FAQ.md) · [English](README.en.md)

<br>

<img src="docs/images/control-center.jpg" alt="Ubuntu 24.04.5 LTS GNOME 46 Wayland & Control Center on Lenovo Xiaoxin Pad Pro 2021" width="90%">

</div>

> **零变砖隔离设计**：原厂 Android 所在的 `boot_a`、`dtbo*`、`vbmeta*`、`super`、`userdata` 以及 `xbl`/`abl`/`tz`/`persist`/`fpinfo` **全程零触碰**。主线内核仅通过 `fastbootd` 刷入空闲副槽 `boot_b`（`< 40 MiB`），完整 Ubuntu 桌面运行在外置 microSD（TF）卡上，随时可通过一条命令无损切回 Android。请在使用前阅读文末[免责声明](#免责声明)。

---

## 实机截图

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/display-90hz.jpg" alt="2560x1600 90 Hz OLED Display Settings" width="100%"><br>
      <sub><b>2.5K OLED 原生双刷（2560×1600 @ 90.00 Hz / 60.00 Hz）</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/system-about.jpg" alt="Ubuntu 24.04.5 LTS System About on TB-J716F" width="100%"><br>
      <sub><b>Ubuntu 24.04.5 LTS ARM64 · 骁龙 870（Cortex-A77 × 4 + Kryo × 4）</b></sub>
    </td>
  </tr>
</table>

---

## 核心亮点

- **真正裸机主线 Linux**：基于上游 **Linux `v6.18.71` LTS** + 18 个分层主题补丁 + 完整板级设备树（`sm8250-lenovo-j716f.dts`），Kryo 585 八核满血运行（Prime 核达 **3.1872 GHz**）。
- **2.5K OLED 原生双刷新率 + Adreno 650 硬加速**：11.5 英寸 `2560×1600` 双 DSI 命令模式 OLED 屏幕支持 **`90 Hz ↔ 60 Hz`** 无缝切换（同 `1.200 GHz` DSI0 PLL VCO 锁频、零闪屏）；Mesa Freedreno（**OpenGL 4.6 / ES 3.2**）与 Turnip（**Vulkan 1.3**）全硬件加速，`glmark2-wayland` 实测 **`1232` 分**。
- **自研 Adreno 650 零拷贝 GPU ISP，打通官方「相机」**：后置 13MP `OV13B10`（含 `DW9763` VCM 中心加权自动对焦 + 单机 OTP 校准 EEPROM）与前置 8MP `S5K4H7` 均通过自研 GLES 3.2 Compute **零拷贝 DMA-BUF GPU ISP**（融合原厂 Chromatix 6 色温 CCM + 17×13×4 LSC + 光流零重影 3DNR）直接输出 30fps 清晰画面，完整适配 Ubuntu 官方 GNOME Snapshot 拍照与 `12 Mbps` 高清 WebM 录像，并保留后置 LED 系统手电筒。
- **四扬声器声学调音 + 双麦 WebRTC 降噪**：ADSP + 4 颗 Cirrus Logic `CS35L41` 加载各自独立腔体保护固件（`prot1..4.bin`），叠加 PipeWire 5 段 biquad 声学 EQ 与双麦 WebRTC 降噪 / 回声消除（并智能过滤状态栏空闲误报图标）。
- **完整二合一笔记本体验**：原装磁吸键盘（全功能键定制映射：ESC / 返回桌面 / 锁屏 / 截图 / 全局 `Win` 组合键 / 一键中英切换）+ Elan 多指触控板 + Goodix 10 点触控与手写笔 + **霍尔磁吸保护盖合盖自动休眠 / 开盖秒亮屏** + SLPI 四轴自动旋屏。
- **全链路无线与视频硬编解**：QCA6390 Wi-Fi 6（开启 PCIe ASPM **L1.1 / L1.2** 深度省电）+ 蓝牙 5.2 + 内置 **TCP `BBR + FQ`** + USB 3.0 SuperSpeed OTG / PD + USB-C **DisplayPort Alt Mode** + Qualcomm **Venus IRIS2** 1080p60 H.264/HEVC/VP9 硬件编解码。
- **长续航、6 GiB 内存与轻量加固**：桌面冷启仅占 **`1.4 GiB`**（可用 **`4.0 GiB`** + `4.5 GiB` `zstd` ZRAM + `earlyoom`），整机启动 **`8.25 s`**、根目录实占 **`5.3 GiB`**；GNOME 电源模式真实联动 CPU/GPU 频点，内置 SSH 仅公钥认证与 IPv4/IPv6 双栈 `ufw` 防火墙；50% 亮度暗色桌面空载 **`1.41 W`**、1080p60 硬解观影 **`1.83 W`**、拔线 `s2idle` 实测 **11 小时真实合盖过夜**仅掉电 `6%`（含 13 分钟亮屏共 `-40.7 mA / 0.165 W`；**纯休眠 `~35–37 mA / ~0.15 W`，每 8 小时仅约 `3.8%`，满电待机约 `8.5 天`，0 误唤醒**）。
- **仿 macOS 原生顶栏网速与控制中心**：状态栏常驻实时上传/下载网速胶囊（息屏/锁屏自动停表零功耗唤醒），点击网速即可弹出原生 GNOME 46 控制中心（三簇 CPU 与 Wi-Fi 实时折线图、内存/zRAM、电芯功率/健康度/循环次数与温控、GPU/屏幕参数、可折叠详情、5 枚圆形快捷硬件开关：`自动旋转` / `保持唤醒` / `90Hz 高刷切换` / `手电筒` / `触控板反向`），并支持内联二次确认**一键无损重启到原厂 Android 或 Fastboot**。
- **100% 开源可复现**：全部内核补丁、设备树、裸机 ARM64 引导垫片、GPU ISP 补丁、构建脚本与硬件逆向记录（[HARDWARE_MAP.md](docs/HARDWARE_MAP.md)）全部公开，不含任何闭源厂商二进制文件。

---

## 支持状态

✅ 已实机验证通过　🟡 部分支持 / 受上游限制　⛔ 非目标

### 系统与性能

| 状态 | 子系统 | 实机验证说明 |
| :---: | :--- | :--- |
| ✅ | 内核与发行版 | Linux `v6.18.71` LTS + Ubuntu `24.04.5 LTS` ARM64（GNOME 46 Wayland），冷启 ~4.5s，`systemd` 0 失败服务 |
| ✅ | CPU 性能与 DVFS | Kryo 585 八核全开（`1.80 / 2.42 / 3.1872 GHz`），GNOME 电源模式实时联动三簇 CPU 与 GPU 频点 |
| ✅ | 6 GiB 内存优化 | 停用 `gnome-software`/`fwupd`/`tracker`，桌面可用 `3.80 GiB` + `4.5 GiB zstd ZRAM` + `earlyoom` + Chrome/Node 内存限额 |
| ✅ | 存储与双系统 | 外置 TF 卡满速 UHS-I SDR104（`202 MHz`, 读 `67–78 MB/s` / 写 `34.5 MB/s`）；内置 UFS 6 LUN 只读安全隔离；`boot_a ↔ boot_b` 一键无损双系统切换，内置 `bootctrl` 永久根治 ZUI 15 7 次重启计数 |
| ✅ | 崩溃诊断 | `pstore/ramoops@b0100000`（2 MiB, ECC=16），硬重启/内核 panic 均可完整保留 `console`/`dmesg` 栈回溯 |

### 显示与输入

| 状态 | 子系统 | 实机验证说明 |
| :---: | :--- | :--- |
| ✅ | OLED 屏幕与双刷 | EDO `RM692E6` `2560×1600` 双 DSI CMD 模式，支持 **`90 Hz` (`89.59 Hz`) ↔ `60 Hz` (`59.69 Hz`)** 在线切换、11-bit VBLANK 同步背光（消除左右半屏调光撕裂）、10-bit `XR30` + UBWC 硬件扫描输出 |
| ✅ | Adreno 650 GPU | Mesa 25.2 Freedreno（OpenGL 4.6 / GLES 3.2）+ Turnip（Vulkan 1.3.318），`glmark2-wayland = 1232`，Chrome/Electron/Qt 原生 Wayland |
| ✅ | 触控屏与手写笔 | Goodix `GT738x`（10 点多点触控 + 12-bit MPP 手写笔），冷启/休眠 100% 稳定无中断风暴 |
| ✅ | 原装磁吸键盘/触控板 | Lenovo HID 键盘（`17EF:610B` 全功能键 `hwdb` 定制映射）+ Elan 多指触控板（`04F3:3164` 轻点/双指滚动/右键区），支持拔下/反折自动弹出虚拟键盘、吸合或外接 USB/蓝牙键盘自动隐藏（`j716f-kbd-dock`） |
| ✅ | 霍尔磁吸保护盖 | `ROHM BU52053NVX`（`TLMM GPIO 121` / `SW_LID`），合盖自动休眠、开盖即刻唤醒亮屏 |
| ✅ | SLPI 传感器与旋屏 | `hexagonrpcd` + `libssc` + `iio-sensor-proxy` 驱动 `bmi220` 加速度计、`ltr308` 环境光、`tmf8801` 接近与指南针；顶栏亮度条集成自动亮度开关与自动旋转快捷开关 |

### 影音与相机

| 状态 | 子系统 | 实机验证说明 |
| :---: | :--- | :--- |
| ✅ | 四扬声器与声学 EQ | ADSP + 4× Cirrus `CS35L41`（独立腔体校准 `prot1..4.bin`）+ PipeWire 5 段声学调音 EQ（仅作用于机身扬声器，外接蓝牙/USB 自动旁路） |
| ✅ | 双麦与 WebRTC 降噪 | LPASS VA/TX 双路 MEMS 麦 + `ES7210`，PipeWire WebRTC 降噪与回声消除默认生效，智能屏蔽顶栏空闲误报图标 |
| ✅ | 前后原生摄像头 | 后摄 13MP `OV13B10`（`DW9763` VCM 中心加权 AF + `AT24` 单机 OTP）+ 前摄 8MP `S5K4H7`，自研 Adreno 650 零拷贝 GPU ISP 30fps，完整适配 Ubuntu 官方「相机」拍照与 `12 Mbps` WebM 录像（30/30 前后连切 0 故障） |
| ✅ | 系统手电筒 | `PM8150L` 后置白光 LED，桌面一键开关 + 多档亮度 + 自动消失通知 |
| ✅ | Venus 硬件视频编解码 | Qualcomm Venus IRIS2 支持 1080p60 H.264 / HEVC / VP9 硬解与 H.264 硬编（修复 `1.0-00093` EOS SFR 固件崩溃） |

### 网络、外设与电源

| 状态 | 子系统 | 实机验证说明 |
| :---: | :--- | :--- |
| ✅ | Wi-Fi 6 & 蓝牙 5.2 | QCA6390 Wi-Fi 6（开启 PCIe ASPM **L1.1 / L1.2** 深度省电）+ 蓝牙 5.2（修复 LE 扩展扫描），内置 **TCP `BBR + FQ`**，支持 mDNS 无线 SSH 调试 |
| ✅ | USB-C 3.0 & DP 输出 | PM8150B PD 3.0 + OTG 双角色（5V Boost 供电）+ QMP Combo PHY + `NB7VPQ904M` + `FSA4480`，支持 USB 3.0 SuperSpeed 与 DP Alt Mode（`DP-1` 就绪） |
| ✅ | 电池、温控与休眠 | `bq27541` 电量计 + 29 路热区温控；`s2idle` 深度休眠（PCIe0/QCA6390 **D3cold**、ADSP `99.96%` & SLPI `100%` 连续深睡、DDR `100%` 锁 **`300 MHz`**、Goodix `L13A/L1C/L14A/S5A` + `NB7VPQ904M` + `ES7210` + DSI/UFS/`dw9768`/USB3/BT 全链路断电、BH201 microSD 18/18 连睡防掉盘）11h 真实过夜实测 **纯休眠 `~0.15 W`（`~36 mA`，含亮屏上限 `0.165 W / 40.7 mA`，0 误唤醒）** |
| 🟡 | 整片 `CXSD / AOSD` | 经硅级探针实锤 Linux 侧已全量清零（`apps_rsc` 8 路 ARC & `SLEEP TCS2` 全零 + LineageOS `disp_rsc` Mode-2 PDC 实测进入 `PWR_CTRL=0x1000` + USB 卸载 + AOSS QMP 修复 + ADSP/SLPI 100% 休眠），剩余门控在闭源 AOP/TZ 固件（全球所有公开 SM8250 主线设备目前均为 `0`） |
| ⛔ | 暂不支持 | 后置 5MP 超广角 `GC5035`、前置红外 `S5K4H7 IR`、FM 收音机 `RTC6226`、侧边指纹识别 |

> 完整分阶段（P0–P9）验收记录与实测指标见 [docs/PORTING_MATRIX.md](docs/PORTING_MATRIX.md)，全部硬件地址/GPIO/供电轨见 [docs/HARDWARE_MAP.md](docs/HARDWARE_MAP.md)。

---

## 核心技术突破

1. **零改 `dtbo_b` 链式引导垫片（`tools/dtb-shim`）**：ZUI 15 ABL 引入 64 位 `ExactMatch` 掩码导致常规主线 DTB 叠加 `dtbo_b` 失败退回 FastBoot。本仓库编写了 2.1 KB 位置无关 ARM64 汇编/C 垫片，让 ABL 正常加载原厂 DTB 后，在 EL1 阶段将 ABL 注入的 `initrd` 与内存范围原位修补至内嵌主线 DTB 并重定位跳转主线 `Image`，彻底告别刷写 `dtbo` / `vbmeta`。
2. **SM8250 7nm 双 DSI CMD 屏 5 项主线级修复（`patches/0002`, `0010`, `0014`）**：定位并根治右半屏黑屏根因（7nm PHY 首次上电漏写 `PLL_SYSTEM_MUXES = 0xc0`）、活态重锁 PLL 超时、DPU `max_linewidth=4096` 双 LM 欠载、10-bit UBWC `-E2BIG` 扫描失败、调光瞬间左右半屏亮度撕裂，并实现同 `400,101 kHz` 像素时钟下的 `90 Hz ↔ 60 Hz` 无缝双刷。
3. **Adreno 650 零拷贝 DMA-BUF GPU 计算 ISP（`scripts/rootfs/camera/libcamera-v0.5.2-j716f.patch`）**：突破 ARM64 平板主线 Linux 缺少硬件 ISP 闭源库的瓶颈，将 `libcamera` SoftISP 迁至 Adreno 650 GLES 3.2 Compute Shader（零拷贝 `imageStore` 直写 DMA-BUF），完整复原原厂 Chromatix 6 色温 3×3 CCM 与 17×13×4 LSC 标定，叠加 5×5 Malvar-He-Cutler / 融合四合一、光流零重影 3DNR 与中心加权 VCM 自动对焦，透明支撑 Ubuntu 官方 GNOME Snapshot。
4. **ZUI 15 7 次重启耗尽永久根治（`j716f-mark-boot-successful`）**：反汇编原厂 `LinuxLoader.efi` 定位 `HandleActiveSlotUnbootable` 条件，在 Linux 端实现轻量只读校验 + 按需置位 `boot_b`/`boot_a` `successful=1` 的等效 `bootctrl` 服务，兼顾安全与免维护。
5. **SM8250 待机深睡与 microSD 唤醒可靠性全链路优化（`patches/0015`–`0018`）**：系统性根治 `ufs-qcom` 车道时钟/XO 泄漏、UFS PHY Runtime PM、`camcc` & DSI PHY `MMCX=64` 泄漏、PCIe0/QCA6390 **D3cold** 断电与 `0.84 s` 快速恢复、SM8250 ADSP `PRI_MI2S_IBIT` 时钟泄漏（ADSP `99.96%` & SLPI `100%` 连续深睡）、`dw9768` 按需供电、CPU DDR 仅活跃投票（`300 MHz`）、Goodix GT738x 休眠断电（连带关断 `L13A/L1C/L14A` 与 `1.9V Buck S5A`）、`NB7VPQ904M` 拔线/休眠关断、`ES7210` 麦偏置与 ADC 空闲断电、PMIC `S4A/S5A AUTO` 与 `L5C LPM`，并修复 BayHub BH201 microSD 连续休眠 `ACMD41` 超时掉盘（18/18 连睡 0 错），将拔线待机功耗从 `-115 mA (~0.49 W)` 降低约 **68%** 至 **11h 真实合盖过夜纯休眠 `~35–37 mA (~0.15 W)`**（含 13 分钟亮屏上限 `-40.7 mA / 0.165 W`，8 小时仅约 `3.8%`，满电待机约 `8.5 天`，0 次误唤醒）。
6. **Qualcomm Venus IRIS2 `1.0-00093` 固件崩溃修复（`patches/0009`）**：根治该版本固件在收到空 H.264 EOS 包时触发 VPU 空指针 SFR 异常，让 GStreamer / FFmpeg 硬件编解码零崩溃运行。

---

## 工作原理

```text
Windows / Linux 主机（仅需 fastboot & SSH）
 └─▶ scripts/boot-test.ps1 ──▶ fastbootd（仅写空闲副槽 boot_b，boot_a 零触碰）
                                      │
                                      ▼
联想小新 Pad Pro 2021（TB-J716F · Snapdragon 870）
 │ 原厂 XBL ──▶ 原厂 ABL（已解锁、零修改）
 │
 ├─▶ slot a (boot_a)：原厂 Android 11 / ZUI 15（完全 untouched，随时一键切回）
 │
 └─▶ slot b (boot_b · 38.46 MiB · v2-shim)
      └─▶ tools/dtb-shim（2.1 KB ARM64 EL1 垫片）
           ├─ 从 ABL FDT 读取 initrd / memory 区间并原位修补主线 DTB
           └─ 2 MiB 对齐重定位跳转主线 Linux v6.18.71 LTS Image
                └─▶ initramfs（8s 救援回退 + USB CDC NCM SSH）
                     └─▶ switch_root ──▶ 外置 microSD 卡（UHS-I SDR104 202 MHz）
                                          └─▶ Ubuntu 24.04.5 LTS（GNOME 46 Wayland）
```

---

## 快速开始

### 硬件与环境准备

- **设备**：联想小新 Pad Pro 2021（`TB-J716F`，已解锁 Bootloader）+ 高速 microSD 卡（建议 A2 / U3，64 GB+）+ USB-C 数据线；
- **主机**：Windows 10/11 + WSL2（Ubuntu 22.04，用于在原生 ext4 下交叉编译 Linux 内核与组装 ARM64 rootfs），或任意原生 Linux x86_64 主机；
- **固件**：从自己设备的原厂 Android 只读提取所需固件 blob（仓库提供自动化只读提取脚本）。

### 构建与部署步骤

0. **克隆本仓库**：
   ```powershell
   git clone https://github.com/jokerD888/j716f-mainline-linux.git
   cd j716f-mainline-linux
   ```
1. **安装 WSL2 交叉编译与构建依赖**：
   ```powershell
   # 将 <REPO_DIR> 替换为你本地的仓库路径（如 /mnt/d/j716f-mainline-linux）
   wsl -d Ubuntu-22.04 -- bash <REPO_DIR>/scripts/wsl-install-deps.sh
   wsl -d Ubuntu-22.04 -- bash <REPO_DIR>/scripts/check-wsl-env.sh
   ```
2. **只读采集本机信息与提取配套固件**（需在原厂 Android 下开启 ADB）：
   ```powershell
   .\scripts\dump-device.ps1
   .\scripts\pull-firmware.ps1
   ```
3. **编译主线 Linux `v6.18.71` 内核、DTB、模块并打包 `boot_b` 镜像**：
   ```bash
   # 在 WSL2 Linux ext4 家目录下执行
   cd ~
   bash <REPO_DIR>/scripts/build-kernel.sh
   bash <REPO_DIR>/scripts/build-initramfs-p1.sh
   bash <REPO_DIR>/scripts/pack-boot-p1.sh \
     <REPO_DIR>/out/initramfs-p1.cpio.gz \
     <REPO_DIR>/out/boot-p10.img
   ```
4. **在 PC 端打包 Ubuntu 24.04.5 LTS ARM64 基础 Rootfs 归档**（生成 `out/ubuntu-noble-arm64-p1.tar.zst`，自动集成 `scripts/install-rootfs-overlays.sh` 下全套配置；此时尚未写入 TF 卡）：
   ```powershell
   wsl -u root -- bash <REPO_DIR>/scripts/build-ubuntu-rootfs.sh
   ```
5. **通过 `fastbootd` 刷入隔离副槽 `boot_b` 并进入 USB 救援模式**：
   ```powershell
   .\scripts\boot-test.ps1 -BootImg .\out\boot-p10.img
   ```
   > **⚠️ 首次启动画面说明（非常重要）**：当外置 TF 卡尚未部署 `LABEL=ubuntu-root` 时，刷完 `boot_b` 重启后屏幕会停在 **「Lenovo Logo + 顶部和底部两条雪花线」**——**这是完全正常的！** 出现两条雪花线说明主线 Linux 内核已成功启动（`simpledrm` 与 `arm-smmu` 重置启动映射所致），`initramfs` 等待 8 秒未找到 TF 卡 rootfs 后已自动进入 **USB CDC NCM 救援模式（`172.16.42.1`）**。此时请保持 USB-C 线连接，在 PowerShell 用 `ping 172.16.42.1` 确认网络连通即可（详情见 [docs/FAQ.md](docs/FAQ.md)）。
6. **将 Ubuntu Rootfs 正式分区写入外置 TF 卡并重启点亮原生 OLED 画面**（仅操作外置 `/dev/mmcblk0`，绝不触碰内置 Android UFS；后续同步配置可用 `.\scripts\sync-rootfs.ps1`）：
   ```powershell
   .\scripts\deploy-p1-sdcard.ps1 -ConfirmFormat
   ssh root@172.16.42.1 reboot
   ```
   重启后系统将从 TF 卡 `switch_root` 并自动加载原生 `msm` + `panel-raydium-rm69380` 驱动，两条雪花线立即消失并切换为清晰的 `2560×1600@90Hz` 原生控制台；随后通过 `ssh root@172.16.42.1`（默认密码 `j716f`）即可按需注入 `prep-p3/p4/p5-firmware.py` 固件并安装 GNOME Wayland 桌面。
7. **随时在 Android (`slot a`) 与 Ubuntu (`slot b`) 之间一键无损切换**（或直接在平板顶栏控制中心一键操作）：
   ```powershell
   .\scripts\switch-os.ps1 -Target status
   .\scripts\switch-os.ps1 -Target android   # 切回原厂 Android
   .\scripts\switch-os.ps1 -Target ubuntu    # 切回 Ubuntu Linux
   ```

---

## 仓库结构与代码规模

截至 P10 稳定性与深睡优化里程碑，仓库共包含 **118 份追踪文件**，原创工程代码（不含 `refs/` 上游参考与文档）约 **22,200 行**（含技术文档超过 **24,600 行**）：

| 目录 / 模块 | 文件数 | 代码行数 | 内容说明 |
| :--- | :---: | :---: | :--- |
| `patches/` (`0001..0018`) | 19 | ~8,360 | 主线 Linux `v6.18.71` 分层内核补丁（双 DSI/60-90Hz、Wi-Fi/BT、Goodix 休眠断电/HID 唤醒防连击、DWC3/NB7VPQ904M/Type-C、4×CS35L41/ES7210/LPASS Runtime PM、Venus、双摄、`dw9768` 按需供电、BH201 microSD 唤醒重试、PCIe0 D3cold & SM8250 深睡全链路优化） |
| `scripts/` & `scripts/rootfs/` | 58 | ~3,620 | 编译打包、统一 `install-rootfs-overlays.sh` / `sync-rootfs.ps1`、双系统安全切槽、PipeWire EQ/AEC、电源 DVFS 联动、键盘 `hwdb`、ZRAM/OOM/journald、SSH 安全加固、UCM2 配置 |
| `scripts/rootfs/camera/*.patch` | 2 | ~4,300 | `libcamera v0.5.2` Adreno 650 零拷贝 GPU ISP / 中心加权 VCM AF / 原厂 Chromatix 标定与 PipeWire `1.4.11` 补丁 |
| `dts/sm8250-lenovo-j716f.dts` | 1 | ~1,850 | 联想 TB-J716F 完整主线板级设备树 |
| `scripts/rootfs/sensors/` (JS/CSS/Patch) | 14 | ~3,300 | 原生 GNOME 46 顶栏实时网速控制中心与平板扩展（实时折线图/5 枚硬件快捷开关/自动旋屏/亮度条自动亮度/电源键亮屏修复/AEC 顶栏图标过滤/一键切系统）与 SLPI 传感器栈补丁 |
| `tools/dtb-shim/` | 4 | ~360 | 2.1 KB 位置无关 ARM64 EL1 裸机引导垫片（C / ASM / Linker Script） |
| `configs/j716f_bringup.fragment` | 1 | ~285 | 精简高通 ARM64 内核配置（压至 `38.01 MiB` / AVB 上限 `40.33 MiB`，含 `BBR+FQ`、`ASPM POWER_SUPERSAVE` 与 `ufw/nftables` 模块） |
| `docs/` + `README*.md` + `LICENSE` | 10 | ~2,420 | 真机硬件事实表、移植验收矩阵、工程工作流、FAQ、中英双语文档与 `docs/images/` 实机高清截图 |
| `refs/` | 6 | ~8,425 | 上游参考设备树、驱动与原厂内核配置基线 |

---

## 致谢

本项目站在开源 Linux 移动硬件社区的肩膀上，特别感谢以下项目与维护者的杰出工作：

- [Linux Kernel](https://kernel.org/) Qualcomm SM8250 / `drm/msm` / `ath11k` / `qcom-camss` / `qdsp6` 上游维护者
- [sm8250-mainline](https://github.com/sm8250-mainline) 与 [postmarketOS](https://postmarketos.org/) 早期 `lenovo-j716f` 硬件线索与基线
- [Mesa 3D](https://mesa3d.org/) Freedreno & Turnip 开源 Adreno GPU 驱动团队
- [libcamera](https://libcamera.org/)、`PipeWire`、`hexagonrpcd` / `libssc` 与 `iio-sensor-proxy` 社区
- [UniXNU](https://github.com/nicolas17) / `UniXNU-j716f` 与 [onepluspad-2pro-macos](https://github.com/yzddmr6/onepluspad-2pro-macos) 提供的硬件参考与工程化开源文档灵感

---

## 许可

本项目采用 **GNU General Public License v2.0 only (`GPL-2.0-only`)** 开源许可（与 Linux 内核补丁及设备树保持一致），详见 [LICENSE](LICENSE)。第三方参考文件（`refs/`）保留其各自原始版权与 SPDX 许可声明。本仓库不分发任何高通、联想或其他厂商的闭源二进制固件。

---

## 免责声明

<details>
<summary>下载、构建或刷写本项目即表示你已阅读并理解以下风险提示（点击展开）</summary>

- 本项目为社区开源实验性硬件移植工程，按“现状（AS IS）”提供，不附带任何明示或默示的担保。
- 解锁 Bootloader 及通过 `fastbootd` 刷写分区始终伴随一定风险。尽管本项目严格采用 A/B 副槽隔离与 TF 卡外置根文件系统，切勿自行尝试刷写 `xbl*`、`abl*`、`tz*`、`persist`、`fpinfo`、`boot_a`、`dtbo*` 等分区，操作前请务必做好个人数据备份。
- 作者及贡献者不对因使用本项目造成的任何数据丢失、设备故障或保修失效承担责任。
- Lenovo、Xiaoxin、Qualcomm、Snapdragon、Adreno、Ubuntu、GNOME 等商标归其各自所有者所有；本项目与上述厂商无任何官方关联。

</details>
