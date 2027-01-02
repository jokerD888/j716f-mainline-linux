#!/usr/bin/env bash
set -euo pipefail

# Build persistent Ubuntu 24.04.5 LTS (noble) ARM64 rootfs for TB-J716F.
# Must be run as root inside WSL2 (`wsl -u root -- bash scripts/build-ubuntu-rootfs.sh`).
# Output: out/ubuntu-noble-arm64-p1.tar.zst

if [ "$(id -u)" -ne 0 ]; then
  echo "ERROR: Run this script as root inside WSL2 (e.g., wsl -u root -- bash $0)." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_WIN="${REPO_WIN:-$(cd "$SCRIPT_DIR/.." && pwd)}"
MOD_TAR="$REPO_WIN/out/kernel-modules.tar.zst"
OUT_TAR="$REPO_WIN/out/ubuntu-noble-arm64-p1.tar.zst"

# Locate WSL native ext4 build root (works whether invoked as root or normal user)
if [ -z "${BUILD_ROOT:-}" ]; then
  FOUND_ROOT="$(find /home -maxdepth 3 -type d -path '/home/*/work/j716f-build' 2>/dev/null | head -n 1 || true)"
  BUILD_ROOT="${FOUND_ROOT:-/root/work/j716f-build}"
fi

CACHE="$BUILD_ROOT/cache"
ROOTFS="$BUILD_ROOT/rootfs/ubuntu-noble-p1"
UBUNTU_TAR_NAME="ubuntu-base-24.04.5-base-arm64.tar.gz"
UBUNTU_TAR="$CACHE/$UBUNTU_TAR_NAME"
UBUNTU_URL="https://cdimage.ubuntu.com/ubuntu-base/releases/24.04/release/$UBUNTU_TAR_NAME"

if [ ! -f "$MOD_TAR" ]; then
  echo "ERROR: missing $MOD_TAR. Run scripts/build-kernel.sh first." >&2
  exit 1
fi

# Auto-detect local WSL proxy (Clash etc.) for download and chroot apt-get
PROXY="${https_proxy:-${HTTPS_PROXY:-${http_proxy:-${HTTP_PROXY:-}}}}"
if [ -z "$PROXY" ]; then
  for port in 7897 7890 10809 10808; do
    if timeout 1 bash -c "</dev/tcp/127.0.0.1/$port" 2>/dev/null; then
      PROXY="http://127.0.0.1:$port"
      break
    fi
  done
fi
if [ -n "$PROXY" ]; then
  export http_proxy="$PROXY"
  export https_proxy="$PROXY"
  echo "Using WSL proxy for build downloads: $PROXY"
fi

mkdir -p "$CACHE" "$(dirname "$ROOTFS")" "$REPO_WIN/out"

echo "=== [1/7] Fetching $UBUNTU_TAR_NAME ==="
if [ ! -f "$UBUNTU_TAR" ]; then
  curl -fSL --retry 3 "$UBUNTU_URL" -o "$UBUNTU_TAR.tmp"
  mv -f "$UBUNTU_TAR.tmp" "$UBUNTU_TAR"
else
  echo "  Using cached $UBUNTU_TAR"
fi
ls -lh "$UBUNTU_TAR"

cleanup_mounts() {
  set +e
  for m in "$ROOTFS/dev/pts" "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys" "$ROOTFS/run"; do
    if mountpoint -q "$m" 2>/dev/null; then
      umount -lf "$m" 2>/dev/null || true
    fi
  done
}
trap cleanup_mounts EXIT

echo "=== [2/7] Extracting Ubuntu 24.04.5 ARM64 base into $ROOTFS ==="
cleanup_mounts
rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"
tar --numeric-owner -xzpf "$UBUNTU_TAR" -C "$ROOTFS"

# Copy qemu-aarch64-static for binfmt_misc chroot execution
cp -f /usr/bin/qemu-aarch64-static "$ROOTFS/usr/bin/qemu-aarch64-static"

# Bind-mount API filesystems for chroot APT
mount --bind /dev "$ROOTFS/dev"
mount --bind /dev/pts "$ROOTFS/dev/pts"
mount -t proc proc "$ROOTFS/proc"
mount -t sysfs sysfs "$ROOTFS/sys"
mount -t tmpfs tmpfs "$ROOTFS/run"

# Temporary resolv.conf for chroot APT
rm -f "$ROOTFS/etc/resolv.conf"
if [ -f /etc/resolv.conf ]; then
  cp -L /etc/resolv.conf "$ROOTFS/etc/resolv.conf"
else
  printf 'nameserver 8.8.8.8\nnameserver 1.1.1.1\n' > "$ROOTFS/etc/resolv.conf"
fi

# Prevent daemons from attempting to start inside chroot during dpkg install
cat > "$ROOTFS/usr/sbin/policy-rc.d" << 'EOF'
#!/bin/sh
exit 101
EOF
chmod 0755 "$ROOTFS/usr/sbin/policy-rc.d"

# Temporary APT proxy inside chroot (removed before packing)
if [ -n "$PROXY" ]; then
  cat > "$ROOTFS/etc/apt/apt.conf.d/99build-proxy" << EOF
Acquire::http::Proxy "$PROXY";
Acquire::https::Proxy "$PROXY";
Acquire::ForceIPv4 "true";
Acquire::Retries "3";
EOF
fi

echo "=== [3/7] Installing Ubuntu 24.04 ARM64 systemd + SSH + diagnostic packages ==="
chroot "$ROOTFS" /usr/bin/env -i \
  HOME=/root \
  TERM=xterm-256color \
  PATH=/usr/sbin:/usr/bin:/sbin:/bin \
  DEBIAN_FRONTEND=noninteractive \
  LANG=C.UTF-8 \
  /bin/bash -euo pipefail -c '
    apt-get update
    apt-get install -y --no-install-recommends \
      systemd systemd-sysv systemd-resolved systemd-timesyncd udev dbus locales tzdata \
      openssh-server sudo python3 python3-pyudev python3-gi iw \
      iproute2 iputils-ping dnsmasq-base net-tools ca-certificates curl \
      kmod i2c-tools hdparm usbutils pciutils evtest util-linux \
      e2fsprogs f2fs-tools dosfstools parted \
      vim-tiny less htop bash-completion zstd file psmisc lsof
    locale-gen en_US.UTF-8
    update-locale LANG=en_US.UTF-8
    ln -sf /usr/share/zoneinfo/Asia/Shanghai /etc/localtime
    echo "Asia/Shanghai" > /etc/timezone
    apt-get clean
    rm -rf /var/lib/apt/lists/*
  '

rm -f "$ROOTFS/usr/sbin/policy-rc.d" "$ROOTFS/etc/apt/apt.conf.d/99build-proxy"

echo "=== [4/7] Installing mainline kernel modules and running depmod ==="
tar --zstd -xpf "$MOD_TAR" -C "$ROOTFS"
KREL="$(ls -1 "$ROOTFS/lib/modules" | head -n 1)"
echo "  Installed /lib/modules/$KREL"
chroot "$ROOTFS" /sbin/depmod -a "$KREL"

echo "=== [5/7] Configuring users, SSH keys, hostname, fstab, and systemd services ==="
echo "j716f-ubuntu" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/hosts" << 'EOF'
127.0.0.1	localhost
127.0.1.1	j716f-ubuntu

::1		localhost ip6-localhost ip6-loopback
ff02::1		ip6-allnodes
ff02::2		ip6-allrouters
EOF

cat > "$ROOTFS/etc/fstab" << 'EOF'
# TB-J716F Mainline Linux P1 (external microSD rootfs; internal Android UFS untouched)
LABEL=ubuntu-root  /  ext4  defaults,noatime,commit=60,errors=remount-ro  0  1
EOF

# Ensure ubuntu user exists (Noble base image already creates UID 1000 ubuntu) with proper groups and password
chroot "$ROOTFS" /bin/bash -euo pipefail -c '
  if ! id -u ubuntu >/dev/null 2>&1; then
    useradd -m -s /bin/bash ubuntu
  else
    usermod -s /bin/bash ubuntu
    mkdir -p /home/ubuntu
    chown ubuntu:ubuntu /home/ubuntu
  fi
  for g in sudo adm dialout plugdev video audio render input; do
    if getent group "$g" >/dev/null 2>&1; then
      usermod -aG "$g" ubuntu
    fi
  done
  echo "ubuntu:ubuntu" | chpasswd
  echo "root:j716f" | chpasswd
'
# Keep least-privilege sudo by default (only 91-j716f-switch-slot is passwordless).
# Set J716F_ALLOW_NOPASSWD=1 explicitly only for local bringup/dev images.
if [ "${J716F_ALLOW_NOPASSWD:-0}" = "1" ]; then
  cat > "$ROOTFS/etc/sudoers.d/90-ubuntu-nopasswd" << 'EOF'
ubuntu ALL=(ALL) NOPASSWD:ALL
EOF
  chmod 0440 "$ROOTFS/etc/sudoers.d/90-ubuntu-nopasswd"
fi

# Install user's SSH public keys into both root and ubuntu
mkdir -p "$ROOTFS/root/.ssh" "$ROOTFS/home/ubuntu/.ssh"
: > "$ROOTFS/root/.ssh/authorized_keys"
PUB_DIRS=()
[ -n "${SSH_PUBKEY_DIR:-}" ] && PUB_DIRS+=("$SSH_PUBKEY_DIR")
[ -d "${HOME:-/root}/.ssh" ] && PUB_DIRS+=("${HOME:-/root}/.ssh")
for d in /mnt/c/Users/*/.ssh; do
  [ -d "$d" ] && PUB_DIRS+=("$d")
done
ADDED_KEYS=0
for d in "${PUB_DIRS[@]}"; do
  for pub in "$d"/*.pub; do
    if [ -f "$pub" ] && ! grep -Fqx "$(cat "$pub")" "$ROOTFS/root/.ssh/authorized_keys" 2>/dev/null; then
      cat "$pub" >> "$ROOTFS/root/.ssh/authorized_keys"
      echo "" >> "$ROOTFS/root/.ssh/authorized_keys"
      echo "  Added SSH key: $(basename "$pub")"
      ADDED_KEYS=$((ADDED_KEYS + 1))
    fi
  done
done
if [ "$ADDED_KEYS" -eq 0 ]; then
  echo "  WARN: No SSH public keys found (set SSH_PUBKEY_DIR=/path/to/.ssh to pre-install keys)."
fi
cp -f "$ROOTFS/root/.ssh/authorized_keys" "$ROOTFS/home/ubuntu/.ssh/authorized_keys"
chmod 0700 "$ROOTFS/root/.ssh" "$ROOTFS/home/ubuntu/.ssh"
chmod 0600 "$ROOTFS/root/.ssh/authorized_keys" "$ROOTFS/home/ubuntu/.ssh/authorized_keys"
chroot "$ROOTFS" chown -R ubuntu:ubuntu /home/ubuntu/.ssh

# SSH server host keys (10-j716f-ssh.conf installed by install-rootfs-overlays.sh when keys exist)
mkdir -p "$ROOTFS/etc/ssh/sshd_config.d" "$ROOTFS/run/sshd"
chroot "$ROOTFS" ssh-keygen -A

# Pin gadget MAC 02:71:6f:00:00:01 to interface name usb0 (prevent udev enx... rename)
# and keep usb0 unmanaged by systemd-networkd so our static 172.16.42.1/24 never gets flushed
mkdir -p "$ROOTFS/etc/systemd/network"
cat > "$ROOTFS/etc/systemd/network/10-usb0-gadget.link" << 'EOF'
[Match]
MACAddress=02:71:6f:00:00:01

[Link]
Name=usb0
EOF
cat > "$ROOTFS/etc/systemd/network/10-usb0-unmanaged.network" << 'EOF'
[Match]
Name=usb0

[Link]
Unmanaged=yes
EOF

# USB gadget & DHCP services (gadget script itself installed from scripts/rootfs/usb/ by overlay installer)
cat > "$ROOTFS/etc/systemd/system/j716f-usb-gadget.service" << 'EOF'
[Unit]
Description=TB-J716F USB CDC NCM Network Gadget (172.16.42.1/24)
After=local-fs.target sys-kernel-config.mount
Before=ssh.service j716f-usb-dhcp.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/usr/local/sbin/j716f-usb-gadget.sh

[Install]
WantedBy=multi-user.target
EOF

# DHCP server on usb0 ONLY (omits router option 3 and DNS option 6 so Windows internet routing is never disrupted)
cat > "$ROOTFS/etc/systemd/system/j716f-usb-dhcp.service" << 'EOF'
[Unit]
Description=TB-J716F USB CDC NCM DHCP Server (dnsmasq on usb0)
After=j716f-usb-gadget.service
Requires=j716f-usb-gadget.service

[Service]
Type=simple
ExecStart=/usr/sbin/dnsmasq --keep-in-foreground --interface=usb0 --bind-interfaces --port=0 --dhcp-range=172.16.42.2,172.16.42.10,255.255.255.0,12h --dhcp-option=3 --dhcp-option=6 --dhcp-leasefile=/run/j716f-usb-dhcp.leases --pid-file=
Restart=on-failure
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF

# Install all TB-J716F overlays from single source of truth (scripts/rootfs/)
bash "$REPO_WIN/scripts/install-rootfs-overlays.sh" "$ROOTFS"

# Enable our services and ensure SSH listens cleanly; mask unnecessary/noisy timers & services
chroot "$ROOTFS" /bin/bash -euo pipefail -c '
  /usr/sbin/dnsmasq --test --interface=usb0 --bind-interfaces --port=0 --dhcp-range=172.16.42.2,172.16.42.10,255.255.255.0,12h --dhcp-option=3 --dhcp-option=6 --dhcp-leasefile=/run/j716f-usb-dhcp.leases --pid-file=
  sshd -t
  visudo -cf /etc/sudoers.d/91-j716f-switch-slot
  ldconfig
  systemd-hwdb update 2>/dev/null || true
  dconf update 2>/dev/null || true
  systemctl enable j716f-usb-gadget.service
  systemctl enable j716f-usb-dhcp.service
  systemctl enable j716f-zram.service
  systemctl enable j716f-mark-boot-successful.service
  systemctl enable j716f-kbd-rebind.service
  systemctl enable j716f-kbd-dock.service
  systemctl enable j716f-power-profile-hook.service
  systemctl enable j716f-irq-affinity.service
  systemctl enable hexagonrpcd-sdsp.service
  systemctl enable systemd-timesyncd.service 2>/dev/null || true
  systemctl enable earlyoom.service 2>/dev/null || true
  # Ubuntu 24.04 defaults to ssh.socket; switch cleanly to always-on ssh.service
  systemctl disable ssh.socket 2>/dev/null || true
  systemctl mask ssh.socket 2>/dev/null || true
  systemctl enable ssh.service
  systemctl mask systemd-networkd-wait-online.service NetworkManager-wait-online.service 2>/dev/null || true
  systemctl mask apt-daily.timer apt-daily-upgrade.timer fstrim.timer fwupd.service fwupd-refresh.timer 2>/dev/null || true
  systemctl mask apport.service e2scrub_reap.service gnome-remote-desktop.service colord.service unattended-upgrades.service 2>/dev/null || true
'

# Clean up build-time artifacts before archiving
echo "=== [6/7] Cleaning chroot and unmounting bind mounts ==="
cleanup_mounts
rm -f "$ROOTFS/usr/bin/qemu-aarch64-static"
: > "$ROOTFS/etc/machine-id"
rm -f "$ROOTFS/etc/resolv.conf"
ln -sf /run/systemd/resolve/stub-resolv.conf "$ROOTFS/etc/resolv.conf"

echo "=== [7/7] Packing rootfs -> $OUT_TAR ==="
tar --numeric-owner --xattrs --xattrs-include='*' --zstd -cpf "$OUT_TAR" -C "$ROOTFS" .
ls -lh "$OUT_TAR"
echo "=== Ubuntu 24.04.5 ARM64 rootfs build complete! ==="
