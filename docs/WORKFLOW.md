# 工程开发规范与高效迭代回路（Workflow）

借鉴 `yzddmr6/onepluspad-2pro-macos` 的单人高产模式，本项目用**硬边界 + 自动闭环 + 补丁分层 + 多 Agent 并行**保障长期高质量交付。

---

## 1. 安全红线（铁律）

1. **绝不触碰关键引导与校准分区**：`xbl*`、`abl*`、`tz*`、`hyp*`、`persist`、`fpinfo`、`modemst*`、`fsg`。
2. **A/B 隔离红线（绝不触碰 `boot_a` / `dtbo*` / `vbmeta*`）**：实测联想 TB-J716F ZUI 15 原厂 ABL 在 bootloader 模式移除了 `fastboot boot`、`flash` 与 `set_active`，且 `abl` 受硬件安全启动验签不可修改。因此全阶段（P0–P8）严格采用 **用户态 `fastbootd` + A/B 副槽隔离模式**：
   - **`slot a` (`boot_a`) 与 `dtbo_*`、`vbmeta_*` 永远只读保留给原厂 Android**，绝不刷写；
   - **仅允许通过 `fastboot reboot fastboot` 进入 `fastbootd`（`is-userspace: yes`）刷写空闲副槽 `boot_b`**，通过 `tools/dtb-shim` (`v2-shim`) 免改 `dtbo_b` 引导主线 Linux；
   - 任何时刻执行 `.\scripts\boot-test.ps1 -ReturnToAndroid`（经 `fastbootd` 执行 `fastboot set_active a && fastboot reboot`）即可 100% 无损回到原厂 Android。
3. **不修改机身 UFS `userdata`**：Ubuntu rootfs 部署在外置三星 128 GB microSD 卡上（写入前须用户明确确认并备份原卡数据）。
4. **电量与温控保护**：未调通充电和温控驱动前，电量低于 40% 时先回 Android 充满电再继续测试，绝不在 Linux 下关闭温控跑烤机。
5. **救砖底牌**：原机 `orig_fpinfo.img` / `orig_persist.img` 及官方 ZUI 15 / ZUI 12.6 9008 线刷包务必离线长期只读备份在本地安全目录中。

---

## 2. 极速迭代闭环（目标：改一行代码 → 真机拿到日志 < 3 分钟）

```text
[1] Windows / WSL2 修改 dts/、patches/、configs/ 或 scripts/rootfs/
       │
[2] WSL2 (20 核 ext4) 增量编译 Image + dtb + modules → pack-boot-p1.sh v2-shim 打包 out/boot-p8.img (~30-90s)
       │
[3] Windows .\scripts\boot-test.ps1 -BootImg out\boot-p8.img (经 fastbootd 仅刷写隔离副槽 boot_b，零触碰 boot_a/dtbo_b)
       │   └─ 纯用户态配置变更可直接 .\scripts\sync-rootfs.ps1 秒级同步，无需重刷内核
       │
[4] 平板启动：
    ├─ 正常上线 → USB NCM (172.16.42.1) / Wi-Fi SSH → collect-p1-logs.ps1 免密 SSH 拉取日志存入 logs/<ts>/
    └─ 异常崩溃 → 刷回 out/known-good/ 兜底镜像或长按 10s 电源键 → 读取 /sys/fs/pstore/{console,dmesg}-ramoops-0
       │
[5] 对比日志与 Known-Good 基线闭环验证；随时可控制中心一键或 switch-os.ps1 -Target android 无损切回 slot a 安卓
```

---

## 3. 代码与补丁分层规范

- **上游主线内核源码**：放在 WSL2 `~/work/j716f-build/linux`，固定跟踪干净的上游 LTS tag（当前 **`v6.18.71`**），**绝不在内核目录里留下未追踪的杂乱修改**。
- **本仓库管理全部自有代码**：
  - `dts/sm8250-lenovo-j716f.dts`：编译前拷贝/软链进内核 `arch/arm64/boot/dts/qcom/`。
  - `configs/j716f_bringup.fragment`：基于 `defconfig` 通过 `scripts/kconfig/merge_config.sh` 合并生成 `.config`。
  - `patches/NNNN-subsystem-desc.patch`：每个补丁只解决一个明确主题（并在 `patches/series` 记录顺序）。
- **Known-Good 归档**：每跑通一个里程碑，必须：
  1. 更新 `docs/PORTING_MATRIX.md` 与 `docs/HARDWARE_MAP.md`；
  2. 将验证通过的镜像复制保存为 `out/known-good/<milestone>-boot.img`；
  3. 提交一个清晰的 Git Commit 并打 Tag（如 `milestone-p0-ssh`）。

---

## 4. 多 Agent 团队协作分工模式

当进入复杂子系统（如面板、Wi-Fi、音频、触控）时，按“**并行准备 → 串行实机验证 → 并行日志排错**”节奏提速：

- **硬件/驱动研究员 Agent**：对比 `device-dump/live_fdt.dts`、Linux 主线同类 SM8250 设备树（如 `sm8250-xiaomi-elish` / `sm8250-oneplus`）、`UniXNU-j716f` 硬件记录，输出精确 DTS 节点与依赖清单。
- **DTS / 内核补丁工程师 Agent**：落地 `dts/`、`configs/` 与 `patches/` 变更，并在 WSL2 内完成交叉编译与 `dtbs_check` 静态检查。
- **审校与回归 Agent**：核查 GPIO 冲突、regulator 电压范围、固件路径拼写与 Kconfig 依赖，避免把低级错误带上真机浪费拔插时间。
- **真机实测与日志归档（主控 + 用户）**：统一经 `fastbootd` 仅刷写隔离副槽 `boot_b`（绝不触碰 `boot_a`）并收集完整日志，避免并发操作同一台物理平板。
