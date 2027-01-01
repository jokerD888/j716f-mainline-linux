# 常见问题（FAQ）

---

### 1. 安装或体验本项目会清空原厂 Android 数据吗？能随时回退吗？

**不会清空任何原厂 Android 数据。**

本项目采用 **A/B 副槽隔离 + 外置 microSD（TF 卡）承载 rootfs** 的零侵入方案：
- 原厂 Android 所在的 `boot_a`、`dtbo_a/b`、`vbmeta_a/b`、`super`、`userdata` 以及 `xbl`/`abl`/`tz`/`persist`/`fpinfo` **全程零修改**；
- 主线 Linux 内核仅刷入空闲副槽 `boot_b`（`< 40 MiB`），Ubuntu 24.04.5 LTS 根文件系统与个人文件全部存放在外置 TF 卡上；
- 任何时候可直接在平板顶部状态栏控制中心点击 **「重启到 Android」**（内置主备 GPT CRC32 校验与二次确认），或连接电脑运行 `.\scripts\switch-os.ps1 -Target android`，即可 100% 无损回到原厂 Android。

---

### 2. 为什么不使用 `fastboot boot`，而必须通过 `fastbootd` 刷入 `boot_b`？

实测联想 TB-J716F ZUI 15（如 `ZUI 15.0.485`）原厂 `ABL` 在 Bootloader 模式下移除了 `fastboot boot`、`fastboot flash` 和 `fastboot set_active` 命令（执行会直接返回 `unknown command`），且 `abl` 受硬件安全启动验签不可修改。

而通过 `fastboot reboot fastboot` 进入高通/联想原厂签名的用户态 **`fastbootd`**（`is-userspace: yes`）后，可以合法地单独刷写空闲副槽 `boot_b` 与切换活动槽位。配合本项目编写的 2.1 KB 裸机垫片 `tools/dtb-shim`（`v2-shim`），还能在**不改动 `dtbo_b`** 的前提下绕过 ZUI 15 ABL 的 64 位精确匹配限制，实现真正的零风险链式引导。

---

### 3. 刷入 `boot_b` 后卡在 Lenovo Logo，且屏幕顶部/底部出现两条雪花线怎么办？

**不要慌，这不是刷砖——恰好相反，出现“Lenovo Logo + 顶部/底部两条雪花线”说明你的主线 Linux 内核已经 100% 启动成功了！**

- **为什么会出现两条雪花线？**
  主线内核在启动极早期会用 `simpledrm` 向原厂启动显存（`cont_splash_mem @ 0x9c000000`）输出控制台，但高通 `arm-smmu`（`15000000.iommu`）初始化时会重置 Bootloader 遗留的显示 SMMU 映射（`preserved 0 boot mappings`）。因此在 `/lib/modules` 里的原生 OLED 驱动（`msm` + `panel-raydium-rm69380`）接管屏幕**之前**，屏幕只在最顶和最底刷出两条紫白/白色雪花线，中间画面保持在 Lenovo Logo。
- **为什么一直停在这个界面没有进系统？**
  绝大多数情况是因为外置 TF 卡尚未真正写入 `LABEL=ubuntu-root` 系统分区（`build-ubuntu-rootfs.sh` 仅在电脑端生成 `out/ubuntu-noble-arm64-p1.tar.zst` 归档，不会直接写卡）。此时 `initramfs` 在等待 8 秒未检测到 TF 卡 rootfs 后，已经自动进入了 **USB CDC NCM 救援模式（`172.16.42.1`）**，由于 `initramfs` 不含原生 OLED DRM 驱动，屏幕会停留在两条雪花线等待电脑连接。
- **正确处理步骤**：
  1. **保持当前画面不要重启**，用 USB-C 线直连电脑，打开 Windows「设备管理器 → 网络适配器」确认已识别出 `UsbNcm Host Device` / USB 以太网卡（若看到带叹号的 CDC NCM 设备，手动更新驱动选微软内置 `UsbNcm` 即可），在 PowerShell 验证连通：
     ```powershell
     ping 172.16.42.1
     ssh root@172.16.42.1
     ```
  2. **把 Ubuntu Rootfs 正式写入外置 TF 卡**（仅操作 `/dev/mmcblk0`，绝不碰内置安卓闪存）：
     ```powershell
     .\scripts\deploy-p1-sdcard.ps1 -ConfirmFormat
     ssh root@172.16.42.1 reboot
     ```
  3. **重启即消失**：重启后系统从 TF 卡挂载 `/` 并加载 `msm` + `panel-raydium-rm69380` 驱动，两条雪花线会立刻消失、切换为原生 `2560×1600@90Hz` 清晰控制台（随后 SSH 进系统注入固件并安装 GNOME 桌面即可）。
  4. **如果已写完 TF 卡仍停在雪花线**：同样先通过 USB `ssh root@172.16.42.1`（默认密码 `j716f`）连入，运行 `dmesg | grep -iE "msm|drm|rm69|mmc"` 检查 `/lib/modules/$(uname -r)` 模块是否与当前 `boot_b` 内核版本一致，以及 `depmod -a` 是否正常执行。

---

### 4. 为什么仓库里不直接提供高通固件或一键整包镜像？

本机所需的 `adsp.mbn`、`slpi.mbn`、`venus.mbn`、`a650_zap.mbn`、QCA6390 Wi-Fi/BT 固件、`CS35L41` 功放保护固件及原厂相机 Chromatix 标定数据均为高通 / 联想 / Cirrus Logic 专有二进制文件，受著作权及平台签名限制，**不得在开源仓库中二次分发**。

本仓库提供完整的只读提取脚本（`scripts/pull-firmware.ps1`、`scripts/prep-p3-firmware.py`、`scripts/prep-p4-firmware.py`、`scripts/prep-p5-firmware.py`），供用户在本地从**自己合法拥有的设备**中只读提取并组装。

---

### 5. Ubuntu 跑在 TF 卡上性能如何？能不能和 Android 双系统装在内置 UFS 闪存里？

- **TF 卡实测性能**：本机板载 BayHubTech BH201 桥接芯片，在主线内核下无需树外驱动即可稳定跑满 **UHS-I SDR104（202 MHz）**，实测顺序读 `67–78 MB/s`、持续写 `~34.5 MB/s`。日常观影、网页浏览、文档写作与中轻度开发流畅；在海量小文件操作（`npm install` / `apt` / 大型代码仓库编译）时会明显慢于内置 UFS 3.1。
- **内置 UFS 双系统可行性**：技术上完全可行（同样保留 `boot_a ↔ boot_b` 切槽），但由于原厂 Android `userdata` 为硬件加密的 `f2fs` 无法在线无损缩容，迁入内置 UFS 需要先手动备份安卓数据、重分区 `userdata` 后再迁移 Ubuntu，有一定操作门槛。本项目默认推荐零清数据的 TF 卡方案作为安全基线。

---

### 6. 6 GiB 物理内存够日常浏览和开发（如 IDE / Chrome / AI 编程）吗？

完全可用，但需要合理配置内存回收策略。本项目在 `scripts/rootfs/memory/` 与 `scripts/rootfs/power/` 中已固化整套 6 GiB 优化：
- 停用 `gnome-software` 自启，屏蔽 `fwupd` 与 `tracker-miner-fs-3`，桌面冷启后实际可用内存达 **`4.0 GiB`**（仅占 **`1.4 GiB`**）；
- 开启 **`4.5 GiB` `zstd` ZRAM**（`vm.swappiness=150`, `page-cluster=0`）并启用 `earlyoom` 保护 `gnome-shell` 与 `sshd`，避免 OOM 卡死；
- 为 Chrome 配置原厂级托管内存节省策略与原生 Wayland（免去 XWayland 额外显存），并在 `/etc/profile.d/j716f-dev-mem.sh` 限制 `NODE_OPTIONS=--max-old-space-size=2048` 与 `MAKEFLAGS=-j4`。

---

### 7. 如何在 `90 Hz` 和 `60 Hz` 刷新率之间切换？会闪屏吗？

直接点击顶栏实时网速打开控制中心点按 **「90Hz 高刷 / 60Hz 省电」** 快捷开关，或在 GNOME **「设置 → 显示器 → 刷新率」** 中随时切换 **`90.00 Hz`** 与 **`60.00 Hz`**。

`patches/0014-drm-panel-rm692e6-dual-refresh-60hz-90hz.patch` 通过延长 60 Hz 模式下的垂直前沿（VFP `20 → 836`, `vtotal = 2448`），使两个模式共享完全一致的 `400,101 kHz` 像素时钟（`DSI0 PLL VCO` 全程锁定 `1,200,302,929 Hz`），并按 `live_fdt.dts` 下发原厂 DDIC 切换指令（`fe 40 → bd 01/05 → fe 00`），因此切换过程中**不会触发 DSI PLL 重锁或右半屏异常**。

---

### 8. 为什么旧版本重启 7 次 Linux 后会进不去系统？现在解决了吗？

**已永久根治。**

ZUI 15 ABL 在每次 `fastboot set_active b` 时会将 `boot_b` 的 GPT 属性设为 `retry=7, successful=0`，每次启动扣减 1 次直至归零标为 `unbootable`。本项目已在 `scripts/rootfs/j716f-mark-boot-successful` 实现了原生 Linux 等效 `bootctrl` 服务：每次成功进入系统后自动校验并恢复 `boot_b`（及备用 `boot_a`）的 `successful=1` 标志，且已正常时零写入退出；同时 `scripts/boot-test.ps1` 在 `slot b` 已激活时跳过重复 `set_active b`，彻底杜绝 7 次计数耗尽。

---

### 9. 电池续航与深度休眠（`s2idle`）目前实际表现如何？

实机拔线（电池实际满充容量 `~7,558 mAh / ~29.2 Wh`，50% 亮度暗色主题、开启 Wi-Fi 与代理）实测：
- **桌面静置**：`~1.41–1.45 W`（理论亮屏待机 ~20 小时）；
- **1080p60 Venus 硬解视频播放**：`~1.83 W`（~15–17 小时）；
- **中等负载编码（4 核 45%）**：`~3.08 W`（~9–10 小时）；
- **满载编译（6 核 100%）**：`~8.13 W`（~3.5–4 小时）；
- **合盖/息屏 `s2idle` 深度休眠（P10 / `v1.2.0`）**：经 P9/P10 全链路深睡大修（PCIe0/QCA6390 **D3cold**、ADSP `99.96%` & SLPI `100%` 连续深睡、DDR `100%` 锁 `300 MHz`、Goodix `L13A/L1C/L14A/S5A` + `NB7VPQ904M` + `ES7210` + DSI/UFS/`dw9768`/USB3/BT 全链路断电与 BH201 microSD 18/18 防掉盘），**11.16 小时真实合盖过夜实测**总掉电仅 `6.0%`（`-454 mAh`，含 13 分钟亮屏上限 `-40.7 mA / 0.165 W`；**纯休眠仅 `~35–37 mA / ~0.15 W`**，每 8 小时约 `3.8%`，满电待机约 **`8.5 天`**，**`0` 次误唤醒**）。*(注：经硅级探针与 LineageOS `disp_rsc` Mode-2 PDC 实测证实，Linux 侧投票已 100% 清零，整片 `CXSD/AOSD` 计数仍为 `0` 属闭源 AOP/TZ 固件门控，全球所有公开 SM8250 主线设备目前均一致。)*

---

### 10. 哪些硬件目前暂不支持？

- 后置 5MP 超广角副摄（`GC5035`）、前置红外摄像头（`S5K4H7 IR`）；
- FM 收音机芯片（`RTC6226`）；
- 侧边指纹识别（Android TrustZone 专有 TA，主线暂未接入）；
- 原厂 20W+ 私有快充协议的软件控制（充电由主板 SMB1390/HL6111R + PM8150B 硬件自主接管，正常充放电与电量计 `bq27541` 均准确工作）。

---

### 11. 如果自己改内核或设备树导致无法启动，怎么快速恢复？

1. **先抓崩溃日志**：长按电源键 10 秒重启或进 FastBoot 刷入已知可用镜像（如 `out/known-good/p9-deep-sleep-boot.img` 或 `p10-mmc-standby-boot.img`），开机后读取 `/sys/fs/pstore/console-ramoops-0` 与 `dmesg-ramoops-0` 即可看到完整崩溃栈；
2. **退回原厂 Android**：进入 FastBoot Mode 后运行 `.\scripts\switch-os.ps1 -Target android`，几秒即可回到毫发无损的原厂 Android。
