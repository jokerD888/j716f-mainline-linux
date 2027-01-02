#!/usr/bin/env bash
set -euo pipefail

# Unified idempotent installer for ALL Lenovo TB-J716F rootfs overlays under scripts/rootfs/.
# Works both offline during rootfs image construction (`install-rootfs-overlays.sh /path/to/rootfs`)
# and live on the tablet (`sudo bash install-rootfs-overlays.sh /`).

TARGET_ROOT="${1:-/}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="${ROOTFS_SRC:-$SCRIPT_DIR/rootfs}"

if [ ! -d "$SRC" ]; then
  echo "ERROR: rootfs overlay directory not found: $SRC" >&2
  exit 1
fi

if [ "$TARGET_ROOT" = "/" ] && [ "$(id -u)" -ne 0 ]; then
  echo "ERROR: live installation into '/' requires root (run with sudo)." >&2
  exit 1
fi

# Strip trailing slash unless root is "/"
if [ "$TARGET_ROOT" != "/" ]; then
  TARGET_ROOT="${TARGET_ROOT%/}"
fi
P=""
[ "$TARGET_ROOT" != "/" ] && P="$TARGET_ROOT"

inst_file() {
  local mode="$1" rel="$2" dst="$3"
  local full_src="$SRC/$rel"
  local full_dst="${P}${dst}"
  if [ ! -f "$full_src" ]; then
    echo "ERROR: missing overlay source: $full_src" >&2
    return 1
  fi
  mkdir -p "$(dirname "$full_dst")"
  tr -d '\r' < "$full_src" > "$full_dst.tmp"
  chmod "$mode" "$full_dst.tmp"
  mv -f "$full_dst.tmp" "$full_dst"
}

inst_sudoers() {
  local mode="$1" rel="$2" dst="$3"
  local full_src="$SRC/$rel"
  local full_dst="${P}${dst}"
  if [ ! -f "$full_src" ]; then
    echo "ERROR: missing sudoers overlay source: $full_src" >&2
    return 1
  fi
  mkdir -p "$(dirname "$full_dst")"
  tr -d '\r' < "$full_src" > "$full_dst.tmp"
  chmod "$mode" "$full_dst.tmp"
  if command -v visudo >/dev/null 2>&1; then
    if ! visudo -cf "$full_dst.tmp"; then
      rm -f "$full_dst.tmp"
      echo "ERROR: visudo validation failed for $full_src; refusing to install." >&2
      return 1
    fi
  fi
  mv -f "$full_dst.tmp" "$full_dst"
}

echo "=== Installing TB-J716F rootfs overlays ($SRC -> $TARGET_ROOT) ==="

# 1. Core kernel modules, DPU, bootctrl & USB gadget
inst_file 0644 "msm-dpu.conf"                       "/etc/modprobe.d/msm-dpu.conf"
inst_file 0644 "j716f-dsp.conf"                     "/etc/modules-load.d/j716f-dsp.conf"
inst_file 0755 "j716f-mark-boot-successful"         "/usr/local/sbin/j716f-mark-boot-successful"
inst_file 0644 "j716f-mark-boot-successful.service" "/etc/systemd/system/j716f-mark-boot-successful.service"
inst_file 0755 "usb/j716f-usb-gadget.sh"            "/usr/local/sbin/j716f-usb-gadget.sh"
inst_file 0644 "usb/99-unmanaged-usb0.conf"         "/etc/NetworkManager/conf.d/99-unmanaged-usb0.conf"
inst_file 0644 "usb/zz-j716f-wifi-powersave.conf"   "/etc/NetworkManager/conf.d/zz-j716f-wifi-powersave.conf"
inst_file 0644 "99-j716f-udc-rebind.rules"          "/etc/udev/rules.d/99-j716f-udc-rebind.rules"

# 2. Audio: ALSA UCM2 & PipeWire speaker EQ + WirePlumber priority rule + WebRTC dual-mic AEC
inst_file 0644 "ucm2/Lenovo-Xiaoxin-Pad-Pro-2021.conf" "/usr/share/alsa/ucm2/Qualcomm/sm8250/Lenovo-Xiaoxin-Pad-Pro-2021.conf"
inst_file 0644 "ucm2/J716F-HiFi.conf"                  "/usr/share/alsa/ucm2/Qualcomm/sm8250/J716F-HiFi.conf"
inst_file 0755 "install-ucm2-links.sh"                 "/usr/local/sbin/j716f-install-ucm2-links.sh"
inst_file 0644 "audio/20-j716f-speaker-eq.conf"        "/etc/pipewire/pipewire.conf.d/20-j716f-speaker-eq.conf"
inst_file 0644 "audio/21-j716f-mic-aec.conf"           "/etc/pipewire/pipewire.conf.d/21-j716f-mic-aec.conf"
inst_file 0644 "audio/52-j716f-speaker-priority.lua"   "/etc/wireplumber/main.lua.d/52-j716f-speaker-priority.lua"

# 3. Cameras, IPA tuning, PipeWire seccomp drop-in, WirePlumber raw-node filter, GStreamer preset & LED flashlight
inst_file 0644 "camera/10-j716f-camera.conf"            "/etc/systemd/user/pipewire.service.d/10-j716f-camera.conf"
rm -f "${P}/etc/pipewire/pipewire.conf.d/10-j716f-camera.conf"
inst_file 0644 "camera/51-j716f-disable-raw-camss.lua"  "/etc/wireplumber/main.lua.d/51-j716f-disable-raw-camss.lua"
inst_file 0644 "camera/99-j716f-camera.rules"           "/etc/udev/rules.d/99-j716f-camera.rules"
inst_file 0644 "camera/j716f-libcamera.conf"            "/etc/ld.so.conf.d/j716f-libcamera.conf"
inst_file 0644 "camera/ov13b10.yaml"                    "/usr/local/share/libcamera/ipa/simple/ov13b10.yaml"
inst_file 0644 "camera/s5k4h7.yaml"                     "/usr/local/share/libcamera/ipa/simple/s5k4h7.yaml"
inst_file 0644 "camera/GstVP8Enc.prs"                   "/usr/share/gstreamer-1.0/presets/GstVP8Enc.prs"
inst_file 0755 "camera/j716f-flashlight"                "/usr/local/bin/j716f-flashlight"
inst_file 0644 "camera/j716f-flashlight.desktop"        "/usr/local/share/applications/j716f-flashlight.desktop"
rm -f "${P}/usr/share/applications/j716f-flashlight.desktop"

# 4. Dual-boot one-click slot switcher (validate sudoers before atomic install)
inst_file 0755 "dualboot/j716f-switch-slot"      "/usr/local/sbin/j716f-switch-slot"
inst_sudoers 0440 "dualboot/91-j716f-switch-slot" "/etc/sudoers.d/91-j716f-switch-slot"
rm -f "${P}/usr/local/bin/j716f-reboot-fastboot"

# 5. Input, keyboard hwdb, touchpad resume & automatic virtual keyboard watcher
inst_file 0755 "input/j716f-i2c-hid-resume"     "/usr/lib/systemd/system-sleep/j716f-i2c-hid-resume"
inst_file 0644 "input/j716f-kbd-rebind.service" "/etc/systemd/system/j716f-kbd-rebind.service"
inst_file 0755 "input/j716f-kbd-dock"           "/usr/local/sbin/j716f-kbd-dock"
inst_file 0644 "input/j716f-kbd-dock.service"   "/etc/systemd/system/j716f-kbd-dock.service"
inst_file 0644 "keyboard/99-j716f-keyboard.hwdb" "/etc/udev/hwdb.d/99-j716f-keyboard.hwdb"

# 6. Memory (4.5 GiB ZRAM, writeback cap, earlyoom, journald 50M cap, Chrome/Node dev limits)
inst_file 0644 "memory/99-j716f-zram.conf"      "/etc/sysctl.d/99-j716f-zram.conf"
inst_file 0644 "memory/earlyoom"                "/etc/default/earlyoom"
inst_file 0644 "memory/j716f-dev-mem.sh"        "/etc/profile.d/j716f-dev-mem.sh"
inst_file 0755 "memory/j716f-zram.sh"           "/usr/local/sbin/j716f-zram.sh"
inst_file 0644 "memory/j716f-zram.service"      "/etc/systemd/system/j716f-zram.service"
inst_file 0644 "memory/j716f_memory.json"       "/etc/opt/chrome/policies/managed/j716f_memory.json"
inst_file 0644 "memory/10-j716f-journald.conf"  "/etc/systemd/journald.conf.d/10-j716f-journald.conf"

# 7. Power, Display, BBR, SLPI sleep, IRQ affinity & Wayland defaults
inst_file 0644 "power/dconf-profile-user"               "/etc/dconf/profile/user"
inst_file 0644 "power/00-j716f-hidpi"                   "/etc/dconf/db/local.d/00-j716f-hidpi"
inst_file 0644 "power/90-j716f-wayland.conf"            "/etc/environment.d/90-j716f-wayland.conf"
inst_file 0644 "power/99-j716f-bbr.conf"                "/etc/sysctl.d/99-j716f-bbr.conf"
inst_file 0644 "power/99-j716f-power.rules"             "/etc/udev/rules.d/99-j716f-power.rules"
inst_file 0755 "power/j716f-power-profile-hook"         "/usr/local/bin/j716f-power-profile-hook"
inst_file 0644 "power/j716f-power-profile-hook.service" "/etc/systemd/system/j716f-power-profile-hook.service"
inst_file 0755 "power/j716f-slpi-sleep"                 "/usr/lib/systemd/system-sleep/j716f-slpi-sleep"
inst_file 0755 "power/j716f-irq-affinity"               "/usr/local/sbin/j716f-irq-affinity"
inst_file 0644 "power/j716f-irq-affinity.service"       "/etc/systemd/system/j716f-irq-affinity.service"
inst_file 0755 "power/j716f-charger-qc-helper"          "/usr/local/sbin/j716f-charger-qc-helper"
inst_file 0644 "power/99-j716f-charger-qc.rules"        "/etc/udev/rules.d/99-j716f-charger-qc.rules"
rm -f "${P}/usr/local/sbin/j716f-power-profile-hook"

# 8. SLPI sensors & GNOME 46 Control Center + Tablet Controls extension
inst_file 0644 "sensors/10-j716f-ssc.conf"          "/etc/systemd/system/iio-sensor-proxy.service.d/10-j716f-ssc.conf"
inst_file 0644 "sensors/81-j716f-ssc-sensors.rules" "/etc/udev/rules.d/81-j716f-ssc-sensors.rules"
inst_file 0644 "sensors/hexagonrpcd-sdsp.service"   "/etc/systemd/system/hexagonrpcd-sdsp.service"
inst_file 0755 "sensors/j716f-auto-rotate"          "/usr/local/bin/j716f-auto-rotate"
inst_file 0644 "sensors/j716f-auto-rotate.service"  "/etc/systemd/user/j716f-auto-rotate.service"
rm -f "${P}/etc/systemd/system/j716f-auto-rotate.service"
inst_file 0644 "sensors/sns_dynamic_sensors"        "/usr/share/qcom/sm8250/lenovo/j716f/sensors/registry/sns_dynamic_sensors"
rm -f "${P}/etc/hexagonrpcd/sns_dynamic_sensors"

EXT_DST="/usr/share/gnome-shell/extensions/j716f-autorotate@lenovo.local"
for ef in metadata.json extension.js controlCenter.js telemetry.js stylesheet.css; do
  inst_file 0644 "sensors/gnome-ext/j716f-autorotate@lenovo.local/$ef" "$EXT_DST/$ef"
done

# 9. Security (key-only SSH when authorized_keys exist) & NTP
if [ -s "${P}/root/.ssh/authorized_keys" ] || [ -s "${P}/home/ubuntu/.ssh/authorized_keys" ]; then
  inst_file 0644 "security/10-j716f-ssh.conf" "/etc/ssh/sshd_config.d/10-j716f-ssh.conf"
  rm -f "${P}/etc/ssh/sshd_config.d/50-j716f.conf" "${P}/etc/ssh/sshd_config.d/99-j716f.conf"
else
  echo "WARN: no authorized_keys found; skipping key-only SSH lockdown to avoid lockout." >&2
fi
inst_file 0644 "timesyncd/10-cn-ntp.conf"     "/etc/systemd/timesyncd.conf.d/10-cn-ntp.conf"

# 10. Enable core systemd units & refresh caches
if [ "$TARGET_ROOT" = "/" ]; then
  if [ -x /usr/local/sbin/j716f-install-ucm2-links.sh ]; then
    /usr/local/sbin/j716f-install-ucm2-links.sh / || true
  fi
  ldconfig 2>/dev/null || true
  update-desktop-database /usr/local/share/applications 2>/dev/null || true
  systemd-hwdb update 2>/dev/null || true
  udevadm control --reload-rules 2>/dev/null || true
  dconf update 2>/dev/null || true
  sysctl --system >/dev/null 2>&1 || true
  systemctl daemon-reload
  systemctl --global enable j716f-auto-rotate.service >/dev/null 2>&1 || true
  for unit in \
    j716f-mark-boot-successful.service \
    j716f-kbd-rebind.service \
    j716f-kbd-dock.service \
    j716f-zram.service \
    j716f-power-profile-hook.service \
    j716f-irq-affinity.service \
    earlyoom.service \
    hexagonrpcd-sdsp.service; do
    if [ -f "/etc/systemd/system/$unit" ] || [ -f "/lib/systemd/system/$unit" ] || [ -f "/usr/lib/systemd/system/$unit" ]; then
      systemctl enable "$unit" >/dev/null 2>&1 || true
    fi
  done
  if systemctl is-active --quiet ssh.service && command -v sshd >/dev/null 2>&1; then
    if sshd -t 2>/dev/null; then
      systemctl reload ssh.service 2>/dev/null || true
    fi
  fi
  if systemctl is-active --quiet systemd-timesyncd.service; then
    systemctl restart systemd-timesyncd.service 2>/dev/null || true
  fi
  echo "=== Live overlay installation & reload complete ==="
else
  # Offline UCM2 symlinks & global user unit enablement
  if [ -x "${P}/usr/local/sbin/j716f-install-ucm2-links.sh" ]; then
    "${P}/usr/local/sbin/j716f-install-ucm2-links.sh" "$TARGET_ROOT" || true
  fi
  mkdir -p "${P}/etc/systemd/user/graphical-session.target.wants"
  ln -sf ../j716f-auto-rotate.service "${P}/etc/systemd/user/graphical-session.target.wants/j716f-auto-rotate.service"
  echo "=== Offline overlay installation complete for $TARGET_ROOT ==="
fi
