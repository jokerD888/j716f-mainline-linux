<div align="center">

# Mainline Linux on Lenovo Xiaoxin Pad Pro 2021 (TB-J716F)

**Turn the classic Snapdragon 870 OLED tablet into a true native Linux ARM64 workstation**

Run upstream mainline **Linux 6.18.71 LTS** and **Ubuntu 24.04.5 LTS (GNOME 46 Wayland)** directly on bare-metal **Lenovo Xiaoxin Pad Pro 2021 (`TB-J716F` / Qualcomm Snapdragon 870 / `SM8250-AC`)**.

Not Termux, proot, chroot, container, or remote desktop: the mainline Linux kernel drives every hardware block natively, while keeping stock Android **100% untouched** for zero-risk one-command dual-booting.

![Linux](https://img.shields.io/badge/Linux-6.18.71_LTS-FCC624?logo=linux&logoColor=black)
![Ubuntu](https://img.shields.io/badge/Ubuntu-24.04.5_LTS_ARM64-E95420?logo=ubuntu&logoColor=white)
![SoC](https://img.shields.io/badge/Snapdragon_870-SM8250--AC-3253DC)
![DualBoot](https://img.shields.io/badge/Dual--Boot-Zero--Touch_Android-2EA44F)
![License](https://img.shields.io/badge/License-GPL--2.0--only-blue)

[Screenshots](#screenshots) · [Highlights](#highlights) · [Hardware Status](#hardware-support-status) · [Engineering Breakthroughs](#key-engineering-breakthroughs) · [How It Works](#how-it-works) · [Quick Start](#quick-start) · [FAQ](docs/FAQ.md) · [简体中文](README.md)

<br>

<img src="docs/images/control-center.jpg" alt="Ubuntu 24.04.5 LTS GNOME 46 Wayland & Control Center on Lenovo Xiaoxin Pad Pro 2021" width="90%">

</div>

> **Zero-Brick A/B Isolation**: Stock Android (`boot_a`, `dtbo*`, `vbmeta*`, `super`, `userdata`) and critical calibration partitions (`xbl*`, `abl*`, `tz*`, `persist`, `fpinfo`) are **never modified**. Mainline Linux is flashed strictly to the inactive `boot_b` slot via `fastbootd` (`< 40 MiB`), and the full Ubuntu 24.04.5 LTS rootfs lives on an external microSD card. Switch back to stock Android anytime with a single command.

---

## Screenshots

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/images/display-90hz.jpg" alt="2560x1600 90 Hz OLED Display Settings" width="100%"><br>
      <sub><b>Native 2560×1600 OLED Dual Refresh Rate (90.00 Hz / 60.00 Hz)</b></sub>
    </td>
    <td align="center" width="50%">
      <img src="docs/images/system-about.jpg" alt="Ubuntu 24.04.5 LTS System About on TB-J716F" width="100%"><br>
      <sub><b>Ubuntu 24.04.5 LTS ARM64 · Snapdragon 870 (SM8250-AC)</b></sub>
    </td>
  </tr>
</table>

---

## Highlights

- **Pure Mainline Bare-Metal Linux**: Built on upstream **Linux `v6.18.71` LTS** with 18 clean topical patchsets and a full board DTS (`sm8250-lenovo-j716f.dts`), unlocking all 8 Kryo 585 cores up to **3.1872 GHz** (`SM8250-AC` Prime OPP).
- **2.5K OLED Dual Refresh Rate (`90 Hz ↔ 60 Hz`) + Adreno 650 GPU**: Native dual-DSI command-mode `2560×1600` OLED with live `90 Hz / 60 Hz` switching at a single locked `1.200 GHz` DSI0 PLL VCO (zero relock flicker), 10-bit `XR30` + UBWC scanout, and Mesa Freedreno (**OpenGL 4.6 / GLES 3.2**) + Turnip (**Vulkan 1.3**, `glmark2-wayland = 1232`).
- **Custom Adreno 650 Zero-Copy GPU Compute ISP for Native Cameras**: Rear 13MP `OV13B10` (with `DW9763` center-weighted VCM autofocus + per-unit `AT24` calibration EEPROM) and Front 8MP `S5K4H7` run at full **30 fps** via a custom GLES 3.2 Compute zero-copy DMA-BUF ISP inside `libcamera` (factory Chromatix 6-CCT CCM, 17×13×4 LSC, motion-gated 3DNR), transparently powering stock Ubuntu GNOME Snapshot photos & `12 Mbps` WebM recording, plus the rear LED flashlight.
- **Quad-Speaker Acoustic DSP + Dual-Mic WebRTC AEC**: ADSP + 4× Cirrus Logic `CS35L41` amplifiers loading per-cavity protection firmware (`prot1..4.bin`), paired with PipeWire 5-band acoustic EQ and dual-MEMS-mic WebRTC noise suppression & acoustic echo cancellation (with clean top-bar idle indicator filtering).
- **True 2-in-1 Laptop Experience**: Original Lenovo magnetic keyboard (`17EF:610B` custom `hwdb` layout), Elan multitouch touchpad (`04F3:3164`), Goodix `GT738x` 10-finger touch & MPP stylus, **ROHM Hall magnetic lid sensor** (`GPIO 121` close-to-sleep / open-to-wake), and SLPI 4-sensor stack (`bmi220` auto-rotate, `ltr308` ALS, `tmf8801` ToF, compass).
- **Full Connectivity & Hardware Video**: QCA6390 Wi-Fi 6 with **PCIe ASPM L1.1 / L1.2** supersave, Bluetooth 5.2, built-in **TCP `BBR + FQ`**, USB 3.0 SuperSpeed OTG/PD, USB-C **DisplayPort Alt Mode**, and Qualcomm **Venus IRIS2** 1080p60 H.264/HEVC/VP9 hardware decode & encode.
- **Tuned for 6 GiB RAM, Fast Boot & Hardened Security**: **`4.0 GiB`** available RAM on full GNOME Wayland desktop (`1.4 GiB` used, **`8.25 s`** boot, **`5.3 GiB`** disk footprint) + `4.5 GiB zstd` ZRAM + `earlyoom`; real CPU/GPU DVFS power profiles; key-only SSH + dual-stack IPv4/IPv6 `ufw`; **`1.41 W`** dark desktop idle, **`1.83 W`** 1080p60 HW video playback, and **11-hour real-world overnight `s2idle`** verified at **`~0.15 W` (`~35–37 mA`) pure sleep** (`0.165 W / 40.7 mA` incl. 13 min screen-on, **`~3.8%` per 8h night**, **`~8.5 days`** full standby, `0` false wakeups, 18/18 microSD reliability).
- **macOS-Inspired Top-Bar Net Speed & Control Center**: Live upload/download speed monitor pill right in the GNOME top bar (auto-pauses on screen blank/lock for zero idle wakeups); click to open the native GNOME 46 Control Center with live Cairo sparklines for 3-cluster CPU and Wi-Fi throughput, RAM/zRAM breakdown, `bq27541` battery health/cycles/wattage/thermals, Adreno 650 GPU & display stats, 5 circular hardware quick toggles (Auto-Rotate, Keep Awake, live `90 Hz ↔ 60 Hz`, Flashlight, Touchpad Natural Scroll), and inline-confirmed **one-click Reboot to Android / Fastboot**.
- **100% Open Source & Reproducible**: Every kernel patch, DTS, bare-metal ARM64 boot shim, GPU ISP patch, rootfs script, and hardware map is tracked cleanly in Git — with zero proprietary firmware blobs redistributed.

---

## Hardware Support Status

✅ Verified Working　🟡 Partial / Upstream Constraint　⛔ Out of Scope

| Category | Subsystem | Status | Verified Details |
| :--- | :--- | :---: | :--- |
| **Core** | Kernel & OS | ✅ | Linux `v6.18.71` LTS + Ubuntu `24.04.5 LTS` ARM64 (GNOME 46 Wayland), `~4.5s` boot, 0 failed units |
| **Core** | CPU / GPU / RAM | ✅ | 8× Kryo 585 (`1.80 / 2.42 / 3.1872 GHz`), Adreno 650 (GL 4.6 / Vulkan 1.3, `glmark2 1232`), `3.80 GiB` free + `4.5 GiB` ZRAM |
| **Core** | Storage & Dual-Boot | ✅ | microSD UHS-I SDR104 (`202 MHz`, `67–78 MB/s` read), UFS 6 LUNs untouched, `boot_a ↔ boot_b` switch + `bootctrl` 7-retry fix |
| **Display** | 2.5K OLED Dual Refresh | ✅ | EDO `RM692E6` `2560×1600`, live **`90 Hz` (`89.59 Hz`) ↔ `60 Hz` (`59.69 Hz`)**, VBLANK-synced 11-bit backlight, 10-bit UBWC |
| **Display** | USB-C DP Alt Mode | ✅ | `mdss_dp` (`DP-1`) + QMP Combo PHY + `NB7VPQ904M` redriver + `FSA4480` + PM8150B TCPM |
| **Input** | Touch, Stylus, Keyboard & Cover | ✅ | Goodix `GT738x` + MPP pen, Lenovo HID keyboard (`17EF:610B`), Elan touchpad (`04F3:3164`), Hall lid switch (`GPIO 121` `SW_LID`), auto on-screen keyboard on detach/fold-back (`j716f-kbd-dock`) |
| **Sensors** | SLPI Sensor Suite | ✅ | `bmi220` accel (auto-rotate), `ltr308` ALS, `tmf8801` ToF, compass via `hexagonrpcd` + `libssc` + `iio-sensor-proxy` |
| **Audio** | Quad Speakers & Dual Mics | ✅ | ADSP + 4× `CS35L41` (`prot1..4.bin`) + PipeWire 5-band EQ; LPASS VA/TX DMIC + `ES7210` + WebRTC AEC/NS |
| **Camera** | Rear 13MP & Front 8MP + Flash | ✅ | `OV13B10` + `DW9763` VCM AF + `AT24` OTP + `S5K4H7`, Adreno 650 zero-copy GPU ISP 30fps, stock GNOME Snapshot `12 Mbps` WebM, `PM8150L` flashlight |
| **Media** | Venus Video Codec | ✅ | IRIS2 1080p60 H.264/HEVC/VP9 HW decode & H.264 HW encode (GStreamer & FFmpeg, EOS SFR crash fixed) |
| **Network** | Wi-Fi 6, BT 5.2 & BBR | ✅ | QCA6390 Wi-Fi 6 (PCIe **ASPM L1.1/L1.2** supersave) + BT 5.2, built-in **TCP `BBR + FQ`**, wireless mDNS SSH |
| **Power** | Battery, Thermal & `s2idle` | ✅ | `bq27541` fuel gauge, 29 thermal zones, power profiles DVFS, PCIe0/QCA6390 **D3cold** (`0.84s` wake), **ADSP `99.96%` & SLPI `100%`** continuous sleep, DDR **`300 MHz`** (`100%`), Goodix `L13A/L1C/L14A/S5A` + `NB7VPQ904M` + `ES7210` + DSI/UFS/`dw9768`/USB3/BT power-down, BH201 microSD 18/18 `s2idle` retry fix (**11h overnight: `~0.15 W` / `~36 mA` pure sleep**, `0.165 W / 40.7 mA` incl. 13m screen-on, `0` false wakeups) |
| **Power** | SoC `CXSD / AOSD` | 🟡 | Silicon-verified clean on Linux side (`apps_rsc` 8 ARCs & `SLEEP TCS2` all-zero, LineageOS `disp_rsc` Mode-2 PDC sleep entered at `PWR_CTRL=0x1000`, USB unbound, AOSS QMP fixed, ADSP/SLPI 100% sleeping); remaining `cxsd/aosd = 0` gate resides in closed AOP/TZ firmware (matches all public SM8250 mainline devices) |
| **N/A** | Excluded Hardware | ⛔ | Rear 5MP ultrawide `GC5035`, front IR `S5K4H7`, FM `RTC6226`, side fingerprint reader |

See [docs/PORTING_MATRIX.md](docs/PORTING_MATRIX.md) and [docs/HARDWARE_MAP.md](docs/HARDWARE_MAP.md) for complete register maps, GPIO tables, and per-milestone verification logs.

---

## Key Engineering Breakthroughs

1. **Zero-Touch `dtbo_b` Chainloader (`tools/dtb-shim`)**: A 2.1 KiB position-independent ARM64 EL1 bare-metal shim that satisfies ZUI 15 ABL's 64-bit `ExactMatch` DTB overlay check using the stock DTB, patches `linux,initrd-*` and memory nodes in-place into the embedded mainline DTB, and relocates & boots mainline `Image` — without touching `dtbo_b`, `vbmeta_b`, or `boot_a`.
2. **SM8250 7nm Dual-DSI Command Mode & Same-VCO Dual Refresh (`patches/0002`, `0010`, `0014`)**: Fixed the right-half black screen (`PLL_SYSTEM_MUXES = 0xc0` omission on first enable), live PLL relock timeouts, `max_linewidth` dual-LM underflows, 10-bit UBWC `-E2BIG` scanout, left/right brightness split, and implemented flicker-free `90 Hz ↔ 60 Hz` switching sharing the exact `400,101 kHz` pixel clock.
3. **Adreno 650 Zero-Copy DMA-BUF GPU Compute ISP (`scripts/rootfs/camera/libcamera-v0.5.2-j716f.patch`)**: Moves `libcamera` SoftISP onto Adreno 650 GLES 3.2 Compute Shaders writing directly into DMA-BUF via `imageStore`, integrating factory Chromatix 6-CCT 3×3 CCMs, 17×13×4 LSC grids, motion-gated 3DNR, and 5×5 center-weighted VCM autofocus for stock GNOME Snapshot.
4. **ZUI 15 7-Retry Boot Slot Counter Cure (`j716f-mark-boot-successful`)**: Reverse-engineered ZUI 15 `LinuxLoader.efi` and implemented a lightweight native Linux `bootctrl` equivalent that preserves `successful=1` on UFS LUN4 GPT with zero unnecessary writes.
5. **SM8250 Deep-Sleep & microSD Resume Reliability Overhaul (`patches/0015`–`0018`)**: Fixed `ufs-qcom` lane/XO clock refcount leak + UFS PHY runtime PM, `camcc-sm8250` & DSI PHY permanent `MMCX=64` leaks, PCIe0/QCA6390 **D3cold** suspend (`0.84 s` recovery), SM8250 ADSP `PRI_MI2S_IBIT` clock leak (**99.96% ADSP & 100% SLPI continuous sleep**), `dw9768` on-demand VCM power, CPU0..7 `QCOM_ICC_TAG_ACTIVE_ONLY` DDR voting (`300 MHz`), Goodix GT738x suspend rail collapse (`L13A/L1C/L14A` + `1.9V` buck `S5A`), `NB7VPQ904M` unplugged/suspend shutdown, `ES7210` idle MICBIAS/ADC power-down, PMIC `S4A/S5A AUTO` & `L5C LPM`, I2C-HID wake-key repeat suppression, and BayHub BH201 microSD `ACMD41` resume drop-out (`18/18` consecutive `s2idle` PASS, 0 errors) — cutting unplugged standby drain by **~68%** from `-115 mA (~0.49 W)` to **`~35–37 mA (~0.15 W)` pure overnight sleep** (`-40.7 mA / 0.165 W` inclusive over 11.16h with 13m screen-on, `~3.8%` per 8h night, `~8.5 days` full standby, `0` false wakeups).

---

## How It Works

```text
Host PC (Windows or Linux, fastboot + SSH)
 └─▶ scripts/boot-test.ps1 ──▶ fastbootd (flashes ONLY inactive boot_b; boot_a untouched)
                                      │
                                      ▼
Lenovo Xiaoxin Pad Pro 2021 (TB-J716F · Snapdragon 870)
 │ Stock XBL ──▶ Stock ABL (unlocked, unmodified)
 │
 ├─▶ slot a (boot_a): Stock Android 11 / ZUI 15 (100% intact, one-command return)
 │
 └─▶ slot b (boot_b · 38.01 MiB · v2-shim)
      └─▶ tools/dtb-shim (2.1 KiB ARM64 EL1 bare-metal shim)
           ├─ Copies initrd & memory bounds from ABL FDT into embedded mainline DTB
           └─ Relocates to 2 MiB alignment and jumps into mainline Linux v6.18.71 Image
                └─▶ initramfs (8s rescue fallback + USB CDC NCM SSH)
                     └─▶ switch_root ──▶ External microSD (UHS-I SDR104 202 MHz)
                                          └─▶ Ubuntu 24.04.5 LTS (GNOME 46 Wayland)
```

---

## Quick Start

0. **Clone this repository**:
   ```powershell
   git clone https://github.com/jokerD888/j716f-mainline-linux.git
   cd j716f-mainline-linux
   ```
1. **Install cross-compilation dependencies (WSL2 Ubuntu 22.04 or native Linux)**:
   ```powershell
   wsl -d Ubuntu-22.04 -- bash <REPO_DIR>/scripts/wsl-install-deps.sh
   wsl -d Ubuntu-22.04 -- bash <REPO_DIR>/scripts/check-wsl-env.sh
   ```
2. **Extract proprietary firmware read-only from your own device (in Android ADB)**:
   ```powershell
   .\scripts\dump-device.ps1
   .\scripts\pull-firmware.ps1
   ```
3. **Build mainline Linux `v6.18.71`, DTB, modules, Ubuntu rootfs archive, and `boot-p10.img`**:
   ```bash
   cd ~
   bash <REPO_DIR>/scripts/build-kernel.sh
   bash <REPO_DIR>/scripts/build-initramfs-p1.sh
   bash <REPO_DIR>/scripts/pack-boot-p1.sh \
     <REPO_DIR>/out/initramfs-p1.cpio.gz \
     <REPO_DIR>/out/boot-p10.img
   # Build Ubuntu 24.04.5 ARM64 base rootfs tarball (out/ubuntu-noble-arm64-p1.tar.zst)
   sudo bash <REPO_DIR>/scripts/build-ubuntu-rootfs.sh
   ```
4. **Flash isolated `boot_b` via `fastbootd` to enter USB rescue mode, then deploy Ubuntu to the microSD card**:
   ```powershell
   .\scripts\boot-test.ps1 -BootImg .\out\boot-p10.img
   ```
   > **Note on first boot ("Lenovo logo + two horizontal snow/static lines")**: Before `LABEL=ubuntu-root` is written to the microSD card, the screen staying on the Lenovo logo with a thin magenta/white static line at the top and bottom is **100% expected** — it proves the mainline kernel booted (`simpledrm` + `arm-smmu` resetting bootloader display mappings before `msm` DRM loads) and `initramfs` has dropped into the **USB CDC NCM rescue shell (`172.16.42.1`)**. Keep USB-C plugged in, verify `ping 172.16.42.1`, then deploy the rootfs to `/dev/mmcblk0` (external microSD only; internal Android UFS is never touched) and reboot:
   ```powershell
   .\scripts\deploy-p1-sdcard.ps1 -ConfirmFormat
   ssh root@172.16.42.1 reboot
   ```
   After reboot, the kernel `switch_root`s onto the microSD card, loads native `msm` + `panel-raydium-rm69380` (`2560×1600@90Hz`), and the snow lines disappear immediately. Connect over `ssh root@172.16.42.1` (default password `j716f`) to install firmware (`prep-p3/p4/p5-firmware.py`) and GNOME Wayland.
5. **Sync rootfs overlays & switch OS anytime**:
   ```powershell
   .\scripts\sync-rootfs.ps1                 # push rootfs overlay updates over SSH
   .\scripts\switch-os.ps1 -Target android   # return to untouched stock Android
   .\scripts\switch-os.ps1 -Target ubuntu    # switch back to Ubuntu Linux
   ```

---

## Credits & License

- Thanks to upstream **Linux Kernel** Qualcomm SM8250 / `drm/msm` / `ath11k` / `qcom-camss` / `qdsp6` maintainers, **sm8250-mainline**, **postmarketOS**, **Mesa Freedreno & Turnip**, **libcamera**, **PipeWire**, **hexagonrpcd / libssc**, **UniXNU**, and **onepluspad-2pro-macos** for reference & inspiration.
- Licensed under **GNU General Public License v2.0 only (`GPL-2.0-only`)** — see [LICENSE](LICENSE). No proprietary Qualcomm/Lenovo/Cirrus firmware blobs are included or redistributed in this repository.
