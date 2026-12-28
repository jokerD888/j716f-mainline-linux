# 联想小新 Pad Pro 2021（TB-J716F）原生 Linux 高性能移植深度研究报告

## 执行摘要

**结论先行：联想小新 Pad Pro 2021（TB-J716F）是一个“非常有希望跑原生 Linux，但距离开箱即用仍有明显板级驱动缺口”的设备。** 它的 Snapdragon 870 属于 Qualcomm SM8250 平台，CPU、UFS、Qualcomm 基础电源/时钟/中断框架以及 Adreno 650 GPU 本身都有较成熟的 Linux 主线基础；尤其值得强调的是，Adreno 650 **并不需要依赖 Android 的闭源用户空间 GPU 驱动才能获得 Linux 3D 加速**：Mesa 的 Freedreno 支持 Adreno 2xx–6xx 的 OpenGL ES 3.2 / OpenGL 4.5，Turnip 支持 Adreno 6xx 的 Vulkan 1.3。真正需要保留的是 GPU/DSP 等少量固件 blob。

更重要的是，TB-J716F 并不是“从零开始”的设备。已有 `sm8250-mainline` 项目为它编写了 `qcom/sm8250-lenovo-j716f` 设备树，postmarketOS 的设备包明确把它标识为 `aarch64`、fastboot 设备、2560×1600 屏幕，并设置了 `deviceinfo_gpu_accelerated="true"`；项目还保存了专门的 J716F 非自由固件仓库。现有代码因此足以作为一个很有价值的 bring-up 基线。

但这个现有移植属于**早期状态**。J716F 的公开 DTS 仍通过 `simple-framebuffer` 描述 2560×1600 显示，而不是完整地把 OLED 面板挂到 Qualcomm DPU/DSI DRM/KMS 管线；源码甚至明确留下了几个 OLED 相关电源轨“尚未支持”的注释。触摸 Goodix GT738x、四颗 Cirrus CS35L41 扬声器、ES7210 ADC、USB-C DP redriver 等硬件在 DTS 中大多只以注释形式被识别，并没有形成完整可工作的板级节点。换句话说，**现在最难的不是 CPU 或 GPU，而是显示面板、电源时序、触控、音频、Wi‑Fi/BT 和低功耗整合。** 

截至 **2026 年 9 月 29 日**，本次检索没有发现 `sm8250-lenovo-j716f.dts` 已进入 Linus Torvalds 的主线设备树；能直接找到的 J716F board support 仍位于 `sm8250-mainline` 的 GitHub/GitLab 分支，而其 GitHub 组织已归档。相反，SM8250 SoC 本身已经存在于主线 Linux 的 Qualcomm 设备树体系内。

因此，若目标是“**尽可能原生 + 尽可能高性能**”，我建议的最终架构不是 Android chroot，也不是 Halium，而是：

> **联想官方解锁 bootloader → 最新主线/接近主线 Linux → 重基 J716F DTS → Qualcomm DRM/DPU + 原生 DSI OLED → msm DRM + Freedreno/Turnip → Wayland → Debian/Arch/postmarketOS 用户空间 → 后续按需运行 Waydroid。**

其中 postmarketOS 最适合充当**硬件 bring-up 与安装框架**；当板级内核成熟后，Debian、Ubuntu、Arch 本身不会有本质硬件差异。现有 postmarketOS 包仍基于较老的 6.0-rc7 内核代码，而 sm8250-mainline Linux 仓库也属于较早期 fork，因此**不建议长期停留在旧 fork；应把其 J716F DTS 和必要补丁逐步 rebase 到较新的上游内核。** 

一个有经验的 ARM/Linux kernel 开发者，大致可以在 **1–3 天得到“能启动、能 SSH、UFS/USB 基本可用”的实验系统**；要达到本地 OLED、硬件 3D、触摸、Wi‑Fi、可靠电源管理的日常桌面状态，现实工程量通常是 **3–8 周**；摄像头、完整音频、硬件视频编解码、深度 suspend 等可能进一步拉长到数月，而且摄像头最终仍可能不值得投入。

最值得优先攻克的顺序是：

**启动 → UFS/rootfs → DPU/DSI/OLED → Adreno → 触摸 → Wi‑Fi/BT → 音频 → suspend/thermal → 视频编解码 → 摄像头。**

不要反过来先折腾桌面发行版；此设备的瓶颈几乎全部位于**内核、设备树与固件**，而不是 Debian 与 Arch 的选择。

## 设备识别与引导基础

### 硬件规格与能够确定到什么程度

设备移植源码把机器明确标为 **“Lenovo Xiaoxin Pad Pro 2021”**，codename 为 `lenovo-j716f`，设备树 `compatible` 为 `"lenovo,j716f", "qcom,sm8250"`。Qualcomm 官方则确认 Snapdragon 870 平台采用 Kryo 585 CPU、Adreno 650 GPU，并集成/支持 FastConnect 6800 无线连接平台；CPU 官方峰值频率为 3.2 GHz。

需要特别区分两个概念：

- **商业 SoC 名称：Snapdragon 870**
- **Linux DT 平台：`qcom,sm8250`**

常见资料会把 Snapdragon 870 的硅片标为 SM8250-AC，但本次用于报告的 Qualcomm 官方页面并没有直接给出这个完整料号，因此下表不把 “SM8250-AC” 当作已由厂商资料确认的板级事实。

| 项目 | TB-J716F 情况 | 可信度 / 依据 |
|---|---|---|
| 型号 | 联想小新 Pad Pro 2021，TB-J716F；Linux codename `lenovo-j716f` | **高**。设备移植配置及 DTS 直接确认。 |
| SoC | Qualcomm Snapdragon 870；DT 平台 `qcom,sm8250` | **高**。Qualcomm 官方 + J716F DTS。 |
| CPU | Kryo 585 八核；峰值 3.2 GHz。公开设备资料通常写为 1×3.2 + 3×2.42 + 4×1.8 GHz | 峰值/架构 **高**；完整 cluster 频率 **中**，Qualcomm 官方页面只直接确认 Kryo 585 和 3.2 GHz 峰值。 |
| GPU | Adreno 650 | **高**。Qualcomm 官方确认。 |
| 内存 | **未指定/未找到可核验的 Lenovo 官方归档容量与 DRAM 料号** | 不把常见销售页面上的“6 GB”提升为确定事实；建议实机读取。 |
| 存储容量 | **未指定/未找到可核验官方容量资料** | 可通过实机 `lsblk` / UFS sysfs 确认。 |
| 存储接口 | **UFS，确认；具体 UFS 2.x/3.x 代际未从板级源码确定** | J716F DTS 明确启用 UFS controller 与 PHY。 |
| microSD | postmarketOS deviceinfo 标记 external storage=true | **中高**，来自现成移植配置。 |
| 屏幕分辨率 | 2560×1600 | **高**。deviceinfo 与 DTS simple framebuffer 一致。 |
| 屏幕尺寸/面板 | 市场规格通常称 11.5 英寸 OLED、90 Hz；**本次未找到仍可访问的 Lenovo 官方规格页完整确认面板料号** | 尺寸/类型可以作为设备识别线索，但面板 controller/DSI 型号仍应标为 **未找到**。 |
| 当前 Linux 显示实现 | simple framebuffer，而非完整 J716F DRM/KMS panel | **高**。DTS 直接确认。 |
| 主触控 | Goodix `GT738x` | **高**，现有 DTS 注释明确识别；但节点尚未真正启用。 |
| 键盘/触控板 | I²C HID keyboard @0x61、touchpad @0x60 的硬件线索 | **高**，来自 DTS 注释/节点。 |
| 扬声器 | 4× Cirrus Logic CS35L41 | **高**，DTS 注释确认。 |
| 音频 ADC | Everest ES7210 四通道 ADC | **高**，DTS 注释确认。 |
| 电量计 | TI bq27541 | **高**，设备树已有实际节点。 |
| PMIC | PM8150 / PM8150B / PM8150L / PM8009 系列 | **高**，SM8250/J716F 设备树代码。 |
| Wi‑Fi/BT 平台能力 | Snapdragon 870 官方支持 FastConnect 6800、Wi‑Fi 6 与 Bluetooth；**J716F 实际射频芯片料号未找到** | 不应把 FastConnect 6800 平台名称直接等同为某个具体 QCA 芯片。 |
| 蜂窝/基带 | Snapdragon 870 平台可搭配 X55 5G Modem-RF；**J716F 板级 DTS 没有提供足够依据证明该平板实际装有蜂窝 modem** | 平台能力 ≠ 平板实际配置。不要因为 Qualcomm 页面写 X55 就推断 J716F 有 5G。 |
| USB | Qualcomm DWC3/USB 可用；旧 J716F DTS 把控制器设置为 `peripheral` | **高**。现有 Linux 移植还没有完整发挥 USB host/Type‑C 功能。 |
| USB-C DP | I²C 总线上发现 Onsemi DP-out redriver 线索；完整 DP Alt Mode 尚未移植 | **高**为硬件线索，**低**为 Linux 功能成熟度。 |
| 摄像头 | 像素、sensor 型号、镜头组合：**未指定/未找到可核验的板级源码信息** | 现有 J716F mainline DTS 未配置摄像头。 |
| 传感器 | Qualcomm SLPI 已有 remoteproc/firmware 配置；具体加速度计/陀螺仪/ALS 等料号 **未找到** | SLPI 可确认，单个 sensor 不应猜测。 |
| 出厂 Android | **本次未从仍可访问的 Lenovo 官方产品档案严格核验**；2021 社区固件资料指向 Android 11/ZUI 时代 | 为避免把社区固件记录当厂商规范，此项按“官方未找到”处理。 |
| 原厂 Android 内核 | **未指定/未找到可靠官方版本字符串** | 最可靠方式是实机 `uname -a` / `getprop`。 |
| PC BIOS | **没有传统 PC BIOS** | 此设备使用 Qualcomm/Android 启动链与 fastboot，不应按 x86 PC 的 BIOS/GRUB 模型理解。 |

这里有一个对 Linux 移植很有价值的“硬件 BOM 片段”：公开 J716F DTS 还识别出 Qualcomm SMB1390、HALO HL6111R、FSA4480 USB‑C 音频开关、RTC6226 FM 接收器等器件。这说明现有代码作者已经进行过较深入的硬件枚举，但不少器件仍停留在“知道它在那里”而非“Linux 已经能驱动”的阶段。

### 启动镜像、分区与 Qualcomm 启动方式

postmarketOS 的 J716F `deviceinfo` 提供了极其重要的 boot image 参数：

```text
flash method       = fastboot
Android boot img   = yes
header version     = 2
page size          = 4096
kernel offset      = 0x00008000
ramdisk offset     = 0x01000000
DTB offset         = 0x01f00000
rootfs sector      = 4096
DTB                = qcom/sm8250-lenovo-j716f
```

这些参数来自已经实际为 J716F 制作 Linux boot image 的项目，比凭经验猜 Android boot image 格式可靠得多。

不过，**本次没有找到一份可验证、完整的 TB-J716F GPT partition dump**，因此不能负责任地声称它一定有哪些 `boot_a/boot_b`、`vendor_boot`、`super`、`dtbo_a/b` 等分区。尤其不要因为“Android 11 时代 Qualcomm 设备通常这么做”就直接把通用 Android 分区表套到 J716F 上。

在实际修改之前，应先从实机生成自己的分区清单：

```bash
adb devices

adb shell 'ls -l /dev/block/by-name'
adb shell 'cat /proc/partitions'
adb shell 'cat /proc/mounts'

adb shell getprop ro.boot.slot_suffix
adb shell getprop ro.boot.dynamic_partitions
adb shell getprop ro.boot.verifiedbootstate
adb shell getprop ro.boot.flash.locked

adb reboot bootloader

fastboot devices
fastboot getvar product
fastboot getvar current-slot
fastboot getvar all 2>&1 | tee tb-j716f-fastboot-vars.txt
```

其中 `current-slot` 返回为空并不等于设备损坏，它也可能表示该 bootloader 不按标准 A/B 接口暴露 slot。**在实际输出确认之前，不应执行诸如 `fastboot flash boot_b ...` 的命令。**

对于固件/“UEFI”的理解也应准确：这台设备不是“开机进入 UEFI Setup → GRUB → Linux”的 PC 模型。更合理的抽象是 Qualcomm secure boot / early boot stages → Android/Qualcomm bootloader → fastboot/Android boot image → kernel+DTB+initramfs。联想 ZUI 官方解锁页面本身显示 bootloader 界面包含 `SECURE BOOT` 与 `DEVICE STATE` 字段。

### Bootloader 能否解锁，以及正确的官方路径

这里有好消息：**联想官方目前仍提供 ZUI bootloader 解锁申请页面，并明确列出“Lenovo 平板”的 fastboot 解锁流程。** 页面要求登录 Lenovo 帐号，提交 fastboot 模式下的 Serial Number 和邮箱，然后获取与设备绑定的 `sn.img`。官方给出的核心命令正是：

```bash
adb reboot bootloader

fastboot flash unlock sn.img
fastboot oem unlock-go
```

联想官方说明第二条命令成功后设备会擦除用户数据并重启；重新进入 fastboot 后应能看到 `DEVICE STATE - unlocked`。官方页面同时明确警告：解锁会清除应用、数据和设置；设备不再适用其所述保修政策；FOTA 更新能力会受到影响；页面甚至把过程描述为不可逆。

因此完整、安全一些的流程应该是：

```bash
# Android 中先开启：
# Developer options -> USB debugging
# Developer options -> OEM unlocking

adb devices
adb shell getprop ro.boot.serialno

# 做完个人数据备份后
adb reboot bootloader

fastboot devices
fastboot getvar product
fastboot getvar all 2>&1 | tee before-unlock.txt

# 从 Lenovo/ZUI 官方页面获得与你序列号对应的 sn.img
fastboot flash unlock sn.img
fastboot oem unlock-go
```

这和 AOSP 的通用 `fastboot flashing unlock` 机制不完全一样。AOSP 文档规定标准 Android unlock 应在用户确认后执行 factory reset，但 Lenovo ZUI 平板额外采用了签名/授权的 `sn.img` 流程，因此 **对 TB-J716F 应优先遵循 Lenovo 的官方命令，而不是直接假定 `fastboot flashing unlock` 就足够。** 

官方入口：

[Lenovo/ZUI Bootloader 解锁页面](https://m.zui.com/iunlock)

### 解锁之后先不要做的事情

最危险的错误是“刚解锁就开始 flash 全套 Qualcomm 分区”。初期绝对没有必要去动 `xbl`、`xbl_config`、`abl`、TrustZone、安全固件或其他 early-boot 分区。这些分区一旦写错，可能从“能 fastboot 恢复”变成需要 EDL/签名 firehose 才能恢复。

优先检查 bootloader 是否支持**临时启动**：

```bash
fastboot boot boot-linux.img
```

如果返回不支持，再考虑 flash。但在此之前先查询：

```bash
fastboot getvar current-slot
fastboot getvar has-slot:boot
```

如果确实确认是 A/B，并且备份了原 boot image，才有理由测试非当前 slot；如果不是 A/B，就不要套用这种做法。

对本项目而言，最理想的第一阶段方案是：

**Android/UFS 尽量不动 + Linux rootfs 先放 microSD + 只改变可恢复的 boot image。**

postmarketOS 的 J716F 配置明确把设备标记为支持 external storage，因此这种开发模式与既有移植方向是吻合的。

## 内核、设备树与驱动成熟度

### 主线基础究竟有多好

SM8250 已经是 Linux Qualcomm ARM64 设备树体系中的正式平台，主线树有 `qcom/sm8250.dtsi`；Snapdragon 870 与 J716F DTS 也明确以 `qcom,sm8250` 作为兼容平台。问题不是“Linux 是否认识这个 SoC”，而是“**Linux 是否知道 TB-J716F 这块具体主板上每一个 regulator、GPIO、DSI lane、I²C 器件和固件应该怎样连接**”。

现存 `sm8250-mainline` 项目则专门定位为 “Mainline Linux for Qualcomm SM8250 devices”，维护过 Linux fork、postmarketOS pmaports 以及 `firmware-lenovo-j716f`。其 GitHub 组织/仓库后来归档，因此适合作为**移植知识库与补丁来源**，不适合不加审查地当作未来长期 kernel branch。

截至报告日期，本次针对 `torvalds/linux` 的 `sm8250-lenovo-j716f` 检索没有找到上游板级 DTS，搜索结果仍落到 sm8250-mainline 的 initial DTS。因此合理策略是**从新上游反向移植 J716F board support，而不是把整机永久锁死在 6.0-rc7/6.2-era fork 上。** 

### 驱动支持矩阵

符号含义：

**✅** 基本具备可用上游路径  
**△** 有明显基础，但 J716F 板级整合不完整  
**❌** 现有 J716F 移植不能视为已支持  
**?** 公开资料不足以判断

| 子系统 | 主线/SoC 基础 | J716F 现状 | 高性能 Linux 判断 |
|---|---|---|---|
| ARM64 / SMP / GIC / timers | ✅ | ✅ | 基础平台不是问题。SM8250 已有主线基础。 |
| CPU DVFS / clocks | ✅/△ | △ | 应走 Qualcomm cpufreq/clock/RPMh 原生路径，而非 Android userspace 调频；需要验证 Snapdragon 870 speed-bin 下能否真正达到 3.2 GHz。Qualcomm 官方峰值为 3.2 GHz。 |
| UFS | ✅ | ✅ | J716F DTS 已启用 UFS controller 和 PHY，是最成熟的本机 I/O 子系统之一。 |
| Adreno 650 内核 DRM | ✅ | △/✅ | msm DRM + Adreno A6xx 有上游生态；J716F postmarketOS 配置还明确标记 GPU accelerated。 |
| OpenGL ES / OpenGL | ✅ | 可行 | Mesa Freedreno 对 Adreno 2xx–6xx 支持最高 GLES 3.2 / GL 4.5。 |
| Vulkan | ✅ | 可行 | Mesa Turnip 对 Adreno 6xx 提供 Vulkan 1.3。 |
| GPU firmware | blob required | ✅ 已有提取物 | J716F firmware repo 包含 `a650_sqe.fw`、`a650_zap.mbn`。 |
| OLED / DSI / DRM KMS | SoC ✅ | **❌/早期** | 这是最大 blocker：J716F DTS 仍用 `simple-framebuffer`；完整 panel/DSI/电源时序未完成。 |
| OLED 电源 | Qualcomm PMIC 基础 ✅ | ❌ | DTS 明确注释有 OLEDB/AB/IBB 等剩余 regulator 未支持。 |
| 主触摸屏 | Linux input 基础有 | ❌/△ | 已识别 Goodix GT738x，但旧 J716F DTS 仅留下器件注释；专用 `goodix_cfg_group.bin` blob 已被项目保存。 |
| 键盘/触控板 | HID-over-I²C ✅ | △ | DTS 已识别 keyboard/touchpad I²C 地址，板级功能仍需验证。 |
| Wi‑Fi | Qualcomm 平台能力 ✅ | ? / ❌ | Snapdragon 870 支持 FastConnect 6800，但 J716F 实际无线芯片料号和 board data 本次未确认；旧 board DTS 未形成完整 WLAN 配置。 |
| Bluetooth | Qualcomm 平台能力 ✅ | ? / ❌ | 同上；不能仅凭 FastConnect 品牌名猜 UART/PCIe 芯片型号。 |
| 扬声器 | codec 可识别 | ❌/△ | 硬件已确定为四颗 CS35L41，但 J716F DTS 中仍主要是注释线索，缺 machine/audio routing。 |
| 麦克风/ADC | 器件已识别 | ❌/△ | ES7210 4-ch ADC 被识别，但完整 ASoC graph 未完成。 |
| ADSP/CDSP | Qualcomm remoteproc 基础 | △ | J716F DTS 已启用并指定 `adsp.mbn`/`cdsp.mbn`。 |
| SLPI / sensors | Qualcomm remoteproc 基础 | △ | `slpi.mbn` 已有；各实际 sensor 型号及 Linux IIO 路径未完成。 |
| 电池 gauge | ✅ | ✅/△ | bq27541 已有 DT 节点，是相对有希望的板级器件。 |
| 充电 | Qualcomm/PMIC 基础 | △ | SMB1390 等器件已识别，但不能据此认定充电/快充策略完整。 |
| USB gadget | ✅ | ✅ | 旧 DTS 显式启用 DWC3 peripheral mode。 |
| USB host / Type‑C role switch | ✅ SoC | △/❌ | 旧 port 强制 `peripheral`，需要补 Type‑C/role-switch/PD 路径。 |
| DisplayPort Alt Mode | SoC/硬件线索有 | ❌ | DTS 仅记录 Onsemi DP redriver，不能视作 DRM DP 已可用。 |
| Camera | Qualcomm ISP 有平台基础 | **❌** | J716F board DTS 中没有成熟 camera sensor graph；sensor 料号也未找到。 |
| 硬件视频编解码 | SM8250 有对应硬件 | △/? | 现有 J716F port 没有足够证据把 VPU/firmware/用户空间路径视为可用，应单独 bring-up。 |
| suspend/resume | SoC 基础存在 | △/高风险 | 在所有 display、remoteproc、regulator、USB、Wi‑Fi 都正确建模之前，不应期待 PC 级可靠的 S2RAM。 |

由此可以得出一个很重要的优先级：

> **GPU 并不是最大的困难。屏幕扫描输出链才是。**

即使你成功得到 `/dev/dri/renderD128`，`glmark2` offscreen 或 Vulkan compute 能在 Adreno 650 上跑，也不等于 OLED 就能够通过真正的 DRM/KMS 以 90 Hz 显示。现有 DTS 的 `simple-framebuffer` 只能证明“bootloader 留下了一块能看的 framebuffer”，它不能替代完整的 panel driver、DSI、DPU、atomic modesetting、DPMS、刷新率切换与电源时序。

### 为什么 Adreno 650 反而是这台机器的一大优势

Mesa 官方 Freedreno 文档非常明确：

- Freedreno 面向 Adreno 2xx–6xx；
- 支持最高 OpenGL ES 3.2；
- 支持 desktop OpenGL 4.5；
- Turnip 是 Adreno 6xx 的 Vulkan 1.3 驱动。

因此，用户问题里举例的“Mali/Adreno/封闭 GPU 驱动”并不应在本机上理解为“必须找 Qualcomm Android proprietary EGL blobs”。对于真正的 mainline Linux，目标应是：

```text
Adreno 650
   ↓
Linux kernel: DRM/msm
   ↓
Mesa Freedreno       Mesa Turnip
OpenGL / GLES        Vulkan
   ↓
GBM + DRM/KMS
   ↓
Wayland compositor
```

真正的 proprietary 依赖主要是**固件 microcode**。sm8250-mainline 的 J716F firmware repo 就保存了：

```text
a650_sqe.fw
a650_zap.mbn
adsp.mbn
cdsp.mbn
goodix_cfg_group.bin
slpi.mbn
```



Mesa 文档还明确以 `/lib/firmware/qcom/a650_sqe.fw` 举例说明 A650 SQE firmware 的位置和调试方法，因此这不是“把 Android libGLES.so 搬过去”的方案，而是**开源内核驱动 + 开源 Mesa + 二进制固件**的现代 Linux 图形栈。

### 设备树与固件：真正需要移植什么

现有板级 DTS：

[sm8250-lenovo-j716f.dts](https://raw.githubusercontent.com/sm8250-mainline/linux/sm8250/v6.2/arch/arm64/boot/dts/qcom/sm8250-lenovo-j716f.dts)

它已经给出了非常好的骨架，包括 model/compatible、PMIC、电池 gauge、UFS、USB、ADSP/CDSP/SLPI 等。

DSP firmware 路径甚至已经在 DTS 中明确，例如：

```text
qcom/sm8250/j716f/adsp.mbn
qcom/sm8250/j716f/cdsp.mbn
qcom/sm8250/j716f/slpi.mbn
```



而 GPU firmware 常见部署路径按 Mesa/内核请求调整，例如：

```text
/lib/firmware/qcom/a650_sqe.fw
/lib/firmware/qcom/a650_zap.mbn
```

实际移植时不要凭印象猜固件路径。最可靠的方法是：

```bash
dmesg -w | grep -Ei 'firmware|remoteproc|adreno|a650|qcom'
```

缺什么文件，内核的 firmware loader 通常会直接打印它请求的完整名称。

对于 stock DT 的提取，建议首先解包原始 `boot.img`，因为 postmarketOS 配置显示该设备的 Linux boot image 使用 **Android boot header v2 并带 DTB**。

```bash
unpack_bootimg --boot_img boot-stock.img --out boot-stock

file boot-stock/*
fdtdump boot-stock/dtb > stock.dts
# 或
dtc -I dtb -O dts -o stock.dts boot-stock/dtb
```

对于 `dtbo`：

```bash
adb shell su -c \
  'dd if=/dev/block/by-name/dtbo of=/sdcard/dtbo.img'

adb pull /sdcard/dtbo.img

mkdtimg dump dtbo.img
```

重点搜索：

```bash
grep -Ei \
 'dsi|panel|oled|goodix|touch|wlan|wifi|qca|bluetooth|camera|camss|cs35|es7210|regulator' \
 stock.dts
```

**OLED 是首要逆向对象。** 现有 mainline DTS 明确记录了几组尚未解决的面板相关 regulator，其中包括 OLEDB 4.925–8.1 V，以及 AB/IBB 类高压轨。 这说明仅仅补一个 `panel@0` 节点不够，必须理解原厂 regulator、电源顺序、reset GPIO、DSI mode flags、初始化 command sequence、TE/vsync 以及 60/90 Hz timing。

## 用户空间、图形栈与最值得采用的方案

### 各种“跑 Linux”方法不是同一层级

这台机器至少有五种不同路线，但只有一种真正满足“原生、高性能”。

| 路线 | 原生程度 | 性能潜力 | 硬件兼容初期 | 长期价值 | 建议 |
|---|---:|---:|---:|---:|---|
| 主线 Linux + J716F DT + DRM/KMS + Mesa | ★★★★★ | ★★★★★ | ★★ | ★★★★★ | **最终目标** |
| postmarketOS + sm8250-mainline 旧 port | ★★★★★ | ★★★ | ★★★ | ★★★ | **最佳 bring-up 起点** |
| Debian/Ubuntu/Arch + 同一主线内核 | ★★★★★ | ★★★★★ | 取决于内核 | ★★★★★ | 内核稳定后任意选 |
| Android vendor kernel + Debian chroot/container | ★★ | CPU 高，Linux 图形有限 | ★★★★★ | ★★ | 临时生产力方案 |
| Halium 类 Android HAL 复用 | ★★★ | ★★★★ | 理论上较好 | ★★ | 不符合“尽量主线”目标 |
| Waydroid | 不是 boot Linux 方法 | Android app 性能可高 | 依赖 Linux 先工作 | ★★★★ | **Linux 成功后的附加层** |
| L4T | 不适用 | — | — | — | NVIDIA Tegra 技术栈，不用于 SM8250 |

已有 postmarketOS 包是非常好的证据：J716F device package 明确依赖 `linux-postmarketos-qcom-sm8250` 和 Mesa Gallium 组件，其 `deviceinfo` 还明确声明 `gpu_accelerated=true`。但当年的 kernel APKBUILD 指向 6.0-rc7-era 的 sm8250-mainline fork，所以它更适合“得到第一屏/第一 shell”，而不是作为 2026 年最终生产 kernel。

**推荐实际顺序：**

先用 postmarketOS 工具链复现旧 port → 确认 boot image/DTB/firmware 正确 → 把 board DTS 重基到新内核 → 再换 Debian/Arch rootfs。

不要先花两天研究“Ubuntu 还是 Debian”。同一个 kernel、DTB 和 firmware 下，发行版对硬件能否启动基本不是决定因素。

### 最终图形栈应长这样

真正高性能的目标是：

```text
OLED
 ↑
DSI panel driver
 ↑
Qualcomm DPU / MDSS
 ↑
DRM/KMS atomic modesetting
 ↑
DRM msm
 ↑
Adreno 650
 ↑
Mesa Freedreno / Turnip
 ↑
GBM / EGL / Vulkan WSI
 ↑
Wayland
 ↑
Weston / Sway / KDE / GNOME
```

Mesa 官方对 A6xx 的支持意味着，**只要 kernel DRM + J716F display path 做完整，理论上没有必要退回 llvmpipe 软件渲染。** 

验证顺序应是：

```bash
# DRM nodes
ls -l /dev/dri

# 内核
dmesg | grep -Ei 'drm|msm|adreno|a650|dpu|dsi'

# OpenGL
eglinfo
glxinfo -B              # Xwayland/X11 时
glmark2-es2-wayland

# Vulkan
vulkaninfo --summary
vkmark

# 应看到 renderer 指向 Adreno/Freedreno/Turnip
# 而不是 llvmpipe
```

若只有：

```text
/dev/fb0
```

但没有正常的 card/render DRM nodes 或 KMS connector，那么“屏幕能亮”依旧不能算完成。

### 触控与多点手势

J716F 的公开 DTS 已把主触控识别成 `goodix,gt738x`，而专用 firmware repo 又包含 `goodix_cfg_group.bin`，这几乎可以肯定触控 bring-up 不能只靠一个通用 I²C 地址就结束。

目标层级应是：

```text
Goodix controller
 ↓
kernel input driver
 ↓
/dev/input/eventX
 ↓
libinput
 ↓
Wayland compositor
 ↓
GNOME/KDE/Sway 等手势逻辑
```

首轮调试：

```bash
cat /proc/bus/input/devices

libinput list-devices
libinput debug-events

evtest /dev/input/eventX
```

如果 Goodix 能报告绝对坐标和 multiple slots，那么 Linux input 层已经解决；旋转、手势、长按、三指/四指动作属于用户空间问题。

### Waydroid、Anbox、Phhusson、Halium、L4T 的定位

Phhusson/Treble GSI 对本项目最大的价值是**硬件侦察**：TB-J716F 社区确实长期存在 GSI 使用记录，这说明其 Android bootloader/Treble 生态相对容易进行实验；但 GSI 本质仍是在 Android vendor stack 上运行 Android，并不能替代 Linux mainline board port。

Halium 的思路则是尽量复用 Android kernel/HAL，适合“先让 Linux 手机 UI 用起来”，但如果你的目标是更新内核、标准 DRM/KMS、Mesa、systemd、长期主线维护，它反而会把你继续绑定到 Android BSP。

Waydroid 应放在**Linux 已经完成之后**：原生 Linux 是 host，Waydroid 只是为 Android app 提供一个容器用户空间。这样才能同时拥有标准 Linux 开发环境和 Android 应用，而不是反客为主。

L4T 是 NVIDIA Tegra/Linux for Tegra 技术路线，与 Qualcomm SM8250 不匹配，不值得投入。

## 实施路线与高性能调优

### 建议的工程流程

```mermaid
flowchart TD
    A[保存 Android 与设备信息] --> B[官方 Lenovo Bootloader 解锁]
    B --> C[读取 GPT/boot/dtbo/firmware]
    C --> D[复现 sm8250-mainline / postmarketOS 旧版启动]
    D --> E[串口不可用时建立 ramoops/pstore/USB 调试]
    E --> F[将 J716F DTS rebase 到新主线内核]

    F --> G[UFS + rootfs + USB]
    G --> H[Qualcomm DPU + DSI + OLED regulator]
    H --> I[DRM/KMS 原生显示]
    I --> J[Adreno 650 + Freedreno/Turnip]

    J --> K[Goodix 触控]
    K --> L[Wi-Fi / Bluetooth]
    L --> M[音频 / 电池 / 充电]
    M --> N[suspend / thermal / DVFS]
    N --> O[视频编解码]
    O --> P[摄像头]
    P --> Q[Debian/Arch/pmOS 稳定用户空间]
```

这条路线有意把 OLED/DRM 排得非常靠前，因为没有 KMS，后面的 GPU 性能优化几乎没有桌面意义。

### 信息采集阶段

在动任何 partition 前保存：

```bash
mkdir -p j716f-dump

adb shell getprop > j716f-dump/getprop.txt
adb shell uname -a > j716f-dump/uname.txt
adb shell cat /proc/cpuinfo > j716f-dump/cpuinfo.txt
adb shell cat /proc/meminfo > j716f-dump/meminfo.txt
adb shell cat /proc/partitions > j716f-dump/partitions.txt

adb shell 'ls -l /dev/block/by-name' \
  > j716f-dump/by-name.txt

adb shell 'find /sys/firmware/devicetree/base \
  -maxdepth 2 -type f 2>/dev/null' \
  > j716f-dump/device-tree-files.txt
```

还应记录：

```bash
adb shell getprop ro.product.device
adb shell getprop ro.board.platform
adb shell getprop ro.boot.hardware
adb shell getprop ro.boot.serialno
adb shell getprop ro.boot.slot_suffix
adb shell getprop ro.boot.verifiedbootstate
adb shell getprop ro.build.version.release
adb shell getprop ro.build.version.security_patch
adb shell uname -r
```

这一步能直接解决本报告中若干“未指定/未找到”：RAM 容量、stock kernel 版本、slot 结构、Android build、AVB 状态等。

### 先复现旧 port，再 rebase

现存项目：

[sm8250-mainline Linux](https://github.com/sm8250-mainline/linux)

[sm8250-mainline pmos-pmaports](https://github.com/sm8250-mainline/pmos-pmaports)

[Lenovo J716F firmware](https://github.com/sm8250-mainline/firmware-lenovo-j716f)

GitHub 项目已经归档，但仍提供关键基线。

第一轮最好原样构建，以排除自己引入的变量：

```bash
export ARCH=arm64
export CROSS_COMPILE=aarch64-linux-gnu-

make defconfig
make -j"$(nproc)" Image modules dtbs
```

真正 rebase 时，则把重点放在：

```text
arch/arm64/boot/dts/qcom/sm8250-lenovo-j716f.dts
```

以及任何旧 fork 中仍未上游的 Qualcomm board patches。

比较 DTS：

```bash
git diff OLD_SM8250_BASE..NEW_MAINLINE -- \
  arch/arm64/boot/dts/qcom/sm8250.dtsi

dtc -I dtb -O dts \
  arch/arm64/boot/dts/qcom/sm8250-lenovo-j716f.dtb \
  > new-j716f.dts
```

**不要机械 cherry-pick 整个 2022/2023 patch stack。** 很多 SM8250 通用代码几年后已经以不同形式 upstream；应尽量只保留 J716F 真正的板级差异。

### 生成 Android boot image

根据 J716F postmarketOS 的参数，一个**概念性**的 mkbootimg 命令会接近：

```bash
mkbootimg \
  --header_version 2 \
  --pagesize 4096 \
  --kernel Image \
  --ramdisk initramfs.cpio.gz \
  --dtb arch/arm64/boot/dts/qcom/sm8250-lenovo-j716f.dtb \
  --kernel_offset 0x00008000 \
  --ramdisk_offset 0x01000000 \
  --dtb_offset 0x01f00000 \
  -o boot-linux.img
```

这些 offset 与 header version 来自现存 J716F port。

但**不要直接复制这条命令去 flash**。正确做法是先把 stock boot image 用：

```bash
unpack_bootimg --boot_img boot-stock.img --format=mkbootimg
```

得到原机全部参数，然后仅替换 kernel、ramdisk、DTB。这样可以避免遗漏 base、tags、cmdline 等设备特有设置。

### 首选调试方法

没有 UART 时，手机/平板内核 bring-up 最大的问题是“黑屏后不知道死在哪里”。建议尽早启用：

```text
CONFIG_PSTORE=y
CONFIG_PSTORE_RAM=y
CONFIG_RAMOOPS=y
CONFIG_DYNAMIC_DEBUG=y
CONFIG_DEBUG_INFO=y
CONFIG_MAGIC_SYSRQ=y
```

如果现有 reserved-memory 已有 ramoops 区域，应优先复用。启动失败重回 Android/recovery 后读取：

```bash
ls /sys/fs/pstore
cat /sys/fs/pstore/*
```

GPU fault 时 Mesa 官方文档还给出了 msm DRM devcoredump 路径：

```bash
ls /sys/devices/virtual/devcoredump/
```

并说明 A6xx 故障时可以保存 `/sys/devices/virtual/devcoredump/**/data`，再配合 Freedreno 工具进行分析。

### 性能优化：CPU

先让主线 Qualcomm DVFS 正常工作，再谈“超频”。

```bash
for p in /sys/devices/system/cpu/cpufreq/policy*; do
    echo "== $p =="
    cat "$p/scaling_driver"
    cat "$p/scaling_available_governors"
    cat "$p/scaling_available_frequencies" 2>/dev/null
done
```

日常桌面推荐先试：

```bash
for p in /sys/devices/system/cpu/cpufreq/policy*; do
    echo schedutil | sudo tee "$p/scaling_governor"
done
```

Benchmark 才临时：

```bash
for p in /sys/devices/system/cpu/cpufreq/policy*; do
    echo performance | sudo tee "$p/scaling_governor"
done
```

关键测试不是“文件里能否写 `performance`”，而是：

```bash
watch -n0.2 \
  'grep . /sys/devices/system/cpu/cpufreq/policy*/scaling_cur_freq'
```

确认 Prime core 真正能否进入 Snapdragon 870 对应的高频 OPP。Qualcomm 官方给出的平台峰值是 3.2 GHz。

如果 mainline 最终只到类似 Snapdragon 865 的较低档位，那么问题可能在 speed-bin/OPP/cpufreq-hw 描述，不应该通过随意修改 voltage table 来暴力解决。

### GPU 调优

正常情况下先不要“锁最高频”，应让 msm/adreno devfreq 做动态调节：

```bash
find /sys/class/devfreq -maxdepth 2 \
  -type f \( -name governor -o -name available_frequencies \) \
  -print -exec cat {} \;
```

确认：

```bash
cat /sys/kernel/debug/dri/0/clients
vulkaninfo --summary
glmark2-es2-wayland
vkmark
```

渲染器应出现 Freedreno/Adreno/Turnip 相关信息，而不是：

```text
llvmpipe
```

Mesa 为 A6xx 提供的是真正硬件 driver，而不是 translation 到软件 renderer。

发生 GPU hang 时：

```bash
dmesg | grep -Ei 'gpu fault|iommu|adreno|msm'
```

Mesa 官方还提供 `TU_DEBUG`、`FD_MESA_DEBUG`、command stream capture 与 devcoredump 机制，应优先使用这些机制分析，而不是立即回退 Android proprietary driver。

### 内存压缩

如果实机确认为 6 GB 左右的内存配置，zram 对浏览器、多任务 Linux 桌面会很有价值；但容量参数应以实机 RAM 为准。

systemd-zram-generator 示例：

```ini
# /etc/systemd/zram-generator.conf

[zram0]
zram-size = ram / 2
compression-algorithm = zstd
swap-priority = 100
```

低延迟优先时可测试 `lz4` 与 `zstd`：

```bash
cat /sys/block/zram0/comp_algorithm
zramctl
swapon --show
```

不建议在这种移动 UFS 设备上简单配置一个巨大永久 swapfile 代替 zram。

### UFS / I/O

先确认 Linux 对应哪个 block device：

```bash
lsblk -o NAME,MODEL,SIZE,ROTA,SCHED
cat /sys/block/sda/queue/scheduler
```

对 UFS 这类低延迟 flash，通常值得对比：

```bash
echo none | sudo tee /sys/block/sda/queue/scheduler
```

与：

```bash
echo mq-deadline | sudo tee /sys/block/sda/queue/scheduler
```

再用同一测试条件测：

```bash
fio --name=randread \
    --filename=/path/to/testfile \
    --size=2G \
    --rw=randread \
    --bs=4k \
    --iodepth=32 \
    --direct=1
```

不要假定 `/dev/sda` 一定是正确 LU；J716F DTS 能确认的是 UFS controller 被启用，而不是你的 Linux rootfs 必定落在某个固定 SCSI device name。

### 调度与中断延迟

通用桌面不建议盲目 pin 所有 IRQ。先测：

```bash
cat /proc/interrupts
mpstat -P ALL 1
perf stat -a sleep 10
```

对明确的实时 workload 才考虑：

```bash
taskset -c 4-7 ./latency-sensitive-app
chrt -f 50 ./latency-sensitive-app
```

内核可考虑：

```text
CONFIG_PREEMPT_DYNAMIC=y
```

然后在确有实时需求时测试 `preempt=full`。移动设备最大的持续性能问题一般仍是**热限制与 power budget**，而不是 scheduler 名字本身。

### 热管理

最不应该做的优化之一是“关闭 thermal throttling”。

正确观测：

```bash
watch -n1 \
 'for z in /sys/class/thermal/thermal_zone*; do
      printf "%s " "$(cat "$z/type" 2>/dev/null)"
      cat "$z/temp" 2>/dev/null
  done'
```

同时记录：

```bash
stress-ng --cpu 8 --timeout 600s
```

期间 CPU/GPU frequency 和温度变化。

目标是让主线 thermal zone、cooling device、cpufreq/devfreq 都建立正确关系，从而在长期 workload 下获得**更高 sustained performance**，而不是追求前 30 秒的最高 benchmark。

### Suspend / Resume

这是最后阶段问题，不应在显示 regulator 都没正确建模时过早要求成功。

查看：

```bash
cat /sys/power/state
cat /sys/power/mem_sleep
```

测试：

```bash
sudo rtcwake -m mem -s 30
```

然后检查：

```bash
journalctl -k -b
dmesg | tail -300
```

需要逐一排除：

```text
OLED regulator
DSI/DRM
GPU
UFS
USB
ADSP/CDSP/SLPI remoteproc
Wi-Fi
Bluetooth
touch controller
charger
```

哪一个在 suspend 前没正确进入低功耗，都可能造成无法唤醒或待机数小时耗尽电池。

### 实施时间表

下表是**有 Linux kernel/ARM64/DT 经验的开发者的主动工程时间**，不是等待时间，也不是承诺工期。

| 阶段 | 工作内容 | 技能要求 | 典型风险 | 预计主动工程量 |
|---|---|---|---|---:|
| 硬件与固件盘点 | getprop、GPT、boot、DTB、dtbo、firmware、原厂 dmesg | adb/fastboot、Android 分区 | 低 | 4–8 小时 |
| 官方 BL 解锁与恢复路径 | Lenovo `sn.img`、验证 fastboot、保存 stock boot | Android bootloader | 数据清空、保修/FOTA | 2–6 小时 |
| 复现旧 postmarketOS port | 构建旧内核、boot image、rootfs | cross compile、pmbootstrap | 旧工具链/补丁失效 | 6–16 小时 |
| Mainline rebase | 把 J716F DTS 搬到较新内核 | Git、DTS、Qualcomm Linux | API/DT binding 变化 | 1–3 天 |
| 基础启动稳定 | UFS、initramfs、rootfs、USB、pstore | kernel debug | 黑屏/boot loop | 1–3 天 |
| OLED DRM/KMS | regulator、DSI、panel、DPU、90 Hz | DRM、MIPI DSI、PMIC | **项目最大难点** | 4–12 天 |
| Adreno 3D | msm DRM、firmware、Freedreno/Turnip | DRM/Mesa | firmware/IOMMU fault | 1–3 天 |
| Goodix 触控 | GPIO/IRQ/regulator/config blob/input | I²C/input | controller variant | 1–5 天 |
| Wi‑Fi/BT | 识别真实芯片、PCIe/UART、firmware/board data | ath/qca/BT | 料号未知 | 2–7 天 |
| Audio | CS35L41×4、ES7210、DSP、ASoC routing | ALSA/ASoC | topology/calibration | 3–10 天 |
| 电池/充电 | gauge/charger/power-supply class | PMIC/power | 充电策略风险 | 2–5 天 |
| Suspend/thermal | runtime PM、remoteproc、regulator、wake IRQ | PM/runtime PM | 随机不唤醒 | 1–3 周 |
| 硬件视频 | VPU firmware、V4L2/userspace | media subsystem | firmware/API | 2–7 天 |
| Camera | sensor、CAMSS、clocks、media graph、libcamera | V4L2/media/ISP | **极高** | 1–4 周以上 |
| 稳定化 | package、OTA kernel、日志、性能/耗电测试 | distro integration | 回归 | 3–7 天 |

现实目标可以分三级：

**可启动 Linux 开发板状态：约 1–3 天。**  
串口/USB shell、UFS 或 microSD rootfs、网络可能通过 USB gadget 解决。

**真正可用的硬件加速平板桌面：约 3–8 周。**  
核心里程碑是 OLED DRM/KMS + Adreno + touch + Wi‑Fi。

**试图达到 Android 原厂硬件覆盖率：约 1–3 个月甚至更久。**  
摄像头、DSP 音频、低功耗和硬件视频经常占掉绝大多数时间，而且摄像头可能最终选择放弃。

### 建议如何做性能可视化

目前没有找到针对 **TB-J716F 原生 mainline Linux** 的足够可靠、可复现 benchmark 数据，因此不应该虚构“Linux 比 Android 快多少”。

实际完成后建议使用**分组柱状图**比较：

```text
Android stock
Linux simplefb / software rendering
Linux DRM/KMS + Freedreno
Linux performance governor benchmark
Linux schedutil sustained benchmark
```

指标分别采用：

```text
CPU: stress-ng / 7zip benchmark
GPU GLES: glmark2-es2-wayland
GPU Vulkan: vkmark
Storage: fio
Network: iperf3
Thermal: 10/20/30 min sustained throughput
Battery: idle/display/video workload mW 或 %/h
```

驱动成熟度则适合用**横向堆叠条形图**，比“雷达图”更容易表达“可用 / 部分可用 / 不可用 / 未知”四种状态。

## 现有案例、风险与最终建议

### 最直接的 J716F 项目

最重要的现有工作并不是泛泛的“Snapdragon Linux 教程”，而是这个专门项目：

[sm8250-mainline GitHub organization](https://github.com/sm8250-mainline)

项目自述目标就是 Qualcomm SM8250 mainline Linux，并包含 J716F 的 Linux、postmarketOS 和 firmware 仓库。

核心仓库：

[Linux kernel fork](https://github.com/sm8250-mainline/linux)

[postmarketOS pmaports](https://github.com/sm8250-mainline/pmos-pmaports)

[J716F non-free firmware](https://github.com/sm8250-mainline/firmware-lenovo-j716f)

[GitLab sm8250-mainline/linux](https://gitlab.com/sm8250-mainline/linux)

GitLab 索引明确记录有提交：

> `arm64: dts: qcom: sm8250-lenovo-j716f: Add initial device tree`

这证明 J716F 曾经真实进入该主线化项目，而不是仅存在一篇概念帖子。

### 同平台设备的经验

**OnePlus 8 / 8 Pro** 是非常有价值的 SM8250 对照设备。已有实际案例把 postmarketOS/Linux boot image、SM8250 DTB 和 Android boot header v2 组合起来运行 Linux，甚至用于 Kubernetes 节点；案例中使用的 `mkbootimg` offset 结构与 J716F postmarketOS 的设备参数非常相似。

该案例还有一个特别值得记住的经验：

> 在没有 serial console 的移动设备上，每次只改一个 DT 变量。

作者在 boot image/DTB 更换后遇到完全不启动的情况，最后只能回到已知可工作的 DT，一项一项增加硬件描述。这同样适用于 J716F。

**Xiaomi Mi Pad 5 Pro（elish）** 则是更加贴近 J716F 的参考，因为它同样属于高性能 Qualcomm 平板场景，sm8250-mainline 有对应 device-tree 工作；OnePlus 的实机 Linux bring-up 文章还直接把 elish 的 SM8250 DTS 作为 PCIe/无线器件配置参考。

这带来一个很实用的策略：遇到 J716F 某项硬件完全没有 DT 例子时，优先在这些同平台 DTS 中搜索：

```bash
grep -R "sm8250" arch/arm64/boot/dts/qcom/
grep -R "ath11k\|wlan\|wifi" arch/arm64/boot/dts/qcom/
grep -R "cs35l41" arch/arm64/boot/dts/
grep -R "goodix" arch/arm64/boot/dts/
```

但**只能复制 binding 思路，不能复制 GPIO、电压、regulator 或 I²C 地址**。

### 最主要的不可避免限制

**显示是第一风险。** 现有 J716F DTS 仍停留在 simple framebuffer，而且明确存在尚未解决的 OLED regulator。若无法取得原厂 panel timing/command sequence，可能会长期只能在 bootloader framebuffer 上显示，无法实现真正的 KMS、90 Hz、DPMS 和正常 suspend。

**触控处于“硬件已识别、软件尚未真正接上”的状态。** Goodix GT738x 和专用 config blob 已经找到，这是利好；但并不能等价为 upstream kernel 直接开一个 Kconfig 就会工作。

**Wi‑Fi/BT 芯片料号仍是关键未知数。** Qualcomm 官方只能告诉我们 Snapdragon 870 平台支持 FastConnect 6800；这不足以决定 J716F 的 PCIe/UART wiring、board file 和具体 firmware。

**音频很可能比想象中复杂。** 公开 DTS 已经辨认四颗 CS35L41 和 ES7210，说明硬件不是“找不到”；困难是 ASoC card、routing、DSP、时钟、电源和可能存在的校准数据。

**摄像头最有可能成为最终残缺功能。** 现有 J716F board port 没有成熟 camera graph，公开资料也没有给出可用于 upstream driver 的具体 sensor identification。即便 Qualcomm CAMSS/ISP 平台支持存在，sensor driver、MIPI CSI routing、clock/regulator、ISP tuning 和用户空间仍是另一套工程。

**硬件视频加速不能和 GPU 加速画等号。** Mesa Freedreno/Turnip 解决的是 3D GPU；H.264/H.265/VP9 等解码依赖独立视频硬件、firmware、内核 media/V4L2 和用户空间整合。Adreno 跑得很好并不自动意味着浏览器视频就能硬解。Mesa 对 A650 的 3D 支持本身则是明确的。

**二进制固件仍不可避免。** `a650_sqe.fw`、`a650_zap.mbn`、ADSP/CDSP/SLPI 固件与 Goodix 配置已经由现有项目收集，这比完全闭源 GPU 用户空间驱动好得多，但依旧不是 100% libre firmware 系统。

**低功耗将比“跑满性能”难。** Android BSP 往往含有大量厂商特有的 remoteproc、charger、panel、Wi‑Fi、thermal 与 suspend 协调逻辑；mainline Linux 想做到合盖数天而非数小时，需要每一个电源域和 wake source 都正确。这通常发生在项目后半程。

**Bootloader 解锁存在明确厂商风险。** Lenovo 官方页面明确写明数据清空、保修政策影响、FOTA 影响以及第三方 ROM 可能导致过热乃至硬件问题；因此在开始前应把这台机器视为开发设备，而不是仍需要官方支持的消费设备。

### 最终推荐路线

若目标只是“今天能在它上面跑 bash、gcc、Python”，继续用 Android + Termux/chroot 显然最快。

但若目标正如问题所说是**尽可能原生、高性能**，最值得投入的路线非常明确：

**第一选择：主线化原生 Linux。**

```text
Lenovo 官方 BL unlock
        ↓
Android boot.img v2
        ↓
新 Linux kernel
        +
sm8250-lenovo-j716f.dtb
        +
initramfs
        ↓
UFS / microSD rootfs
        ↓
qcom DPU + DSI + OLED
        ↓
DRM/msm
        ↓
Adreno 650
        ↓
Freedreno / Turnip
        ↓
GBM + Wayland
        ↓
Debian / Arch / postmarketOS
```

这个方案一旦把显示打通，其技术质量会远胜“Android kernel + Linux chroot”：CPU 直接运行 AArch64 Linux，UFS 走标准 block stack，GPU 走 upstream DRM/Mesa，桌面走标准 Wayland，后续升级 kernel/Mesa 的成本也最低。Freedreno/Turnip 对 Adreno 650 的存在，使这条路线比很多使用封闭 Mali 用户空间栈的旧 Android 平板更有吸引力。

**最合理的第一阶段成果**不是 GNOME 桌面，而是：

```text
新主线 kernel
+ J716F DTS
+ pstore
+ USB gadget network
+ UFS / microSD root
+ SSH
```

然后才是：

```text
OLED DRM/KMS
→ GPU
→ touch
→ Wi‑Fi
→ audio
→ suspend
```

而不是一次性启用全部设备。

最后，对这台设备的整体可行性可以概括为：

| 目标 | 评估 |
|---|---|
| 启动真正的 ARM64 Linux kernel | **高可行** |
| Debian/Arch/postmarketOS 原生 rootfs | **高可行** |
| CPU 原生高性能 | **高可行** |
| UFS 原生高速 I/O | **高可行** |
| Adreno 650 OpenGL/Vulkan | **高可行，Mesa 路径成熟** |
| OLED 完整 DRM/KMS | **中等，且是当前最大工程点** |
| 90 Hz | **依赖 OLED/DSI 完整移植后再验证** |
| 多点触控 | **中等偏高，已有 Goodix 身份/firmware 线索** |
| Wi‑Fi/BT | **中等，首先必须确定实际无线芯片** |
| 四扬声器完整音频 | **中等偏低，需 ASoC/DSP 整合** |
| USB-C DP | **中等偏低，硬件线索存在但 Linux port 不完整** |
| Suspend/resume 与 Android 同级 | **中低，需要大量稳定化工作** |
| 硬件视频解码 | **中等，需要独立 bring-up** |
| 摄像头 | **低到中，最可能长期缺失** |
| 蜂窝网络 | **当前不应假定硬件存在** |
| 完全无 proprietary blob | **不可实现；GPU/DSP 等需 firmware** |
| 达到“Linux 高性能平板” | **值得做，核心前提是攻克 OLED DRM/KMS** |

### 主要参考链接

最值得保存的上游/项目资料如下：

[Qualcomm Snapdragon 870 官方产品页](https://www.qualcomm.com/smartphones/products/8-series/snapdragon-870-5g-mobile-platform) — Kryo 585、3.2 GHz、Adreno 650、FastConnect 6800 等平台能力。

[Lenovo/ZUI 官方 Bootloader 解锁](https://m.zui.com/iunlock) — `sn.img`、`fastboot flash unlock`、`fastboot oem unlock-go` 以及保修/数据风险。

[AOSP：Lock and unlock the bootloader](https://source.android.com/docs/core/architecture/bootloader/locking_unlocking) — Android 标准 bootloader unlock/security model。

[sm8250-mainline](https://github.com/sm8250-mainline) — SM8250 mainline 移植项目总入口。

[sm8250-mainline Linux](https://github.com/sm8250-mainline/linux) — J716F initial board kernel tree。

[sm8250-mainline postmarketOS pmaports](https://github.com/sm8250-mainline/pmos-pmaports) — `device-lenovo-j716f` 与 kernel package。

[J716F deviceinfo](https://raw.githubusercontent.com/sm8250-mainline/pmos-pmaports/master/device-lenovo-j716f/deviceinfo) — boot image header、offset、分辨率、fastboot、DTB 等关键参数。

[J716F DTS](https://raw.githubusercontent.com/sm8250-mainline/linux/sm8250/v6.2/arch/arm64/boot/dts/qcom/sm8250-lenovo-j716f.dts) — 本报告最重要的板级硬件来源。

[J716F firmware](https://github.com/sm8250-mainline/firmware-lenovo-j716f) — A650、ADSP/CDSP/SLPI、Goodix blobs。

[Mesa Freedreno / Turnip 官方文档](https://docs.mesa3d.org/drivers/freedreno.html) — Adreno 650 的 OpenGL/GLES/Vulkan 路线以及 GPU 调试方法。

[Linux 主线源码](https://github.com/torvalds/linux) — 最终 rebase 目标；SM8250 SoC 已有上游基础，但本次检索未发现 J716F 板级 DTS 已进入该树。

[sm8250-mainline GitLab mirror](https://gitlab.com/sm8250-mainline/linux) — 可检索 J716F initial device-tree commit。

**综合判断：这不是一个“刷个 Ubuntu 镜像就结束”的项目，但它也绝非从零逆向。** 现存 J716F DTS、postmarketOS device package、专用 firmware bundle、SM8250 upstream 基础，以及 Adreno 650 上成熟的 Freedreno/Turnip，已经解决了最令人担心的一半问题。真正决定它最终能否成为一台“原生、高性能 Linux 平板”的，是能否把现有 `simple-framebuffer` 时代的 OLED 支持推进到**完整 Qualcomm DRM/DPU/DSI/KMS**，随后把 Goodix、无线、电源和音频逐层补齐。就投入回报而言，**OLED/KMS → Adreno → Touch → Wi‑Fi** 是最应该集中精力的主线；摄像头则应放到所有日常功能稳定之后。