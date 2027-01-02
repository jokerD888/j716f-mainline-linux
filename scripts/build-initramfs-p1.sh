#!/usr/bin/env bash
set -euo pipefail

# Build ARM64 P1/P11 switch_root + USB CDC NCM rescue initramfs (Ubuntu 24.04 Noble).
# Smart root resolution:
#   1. If cmdline specifies root=..., honor it.
#   2. Otherwise prefer internal UFS 3.1 PARTLABEL=ubuntu_rootfs (F2FS LZ4 or ext4),
#      falling back seamlessly to external microSD LABEL=ubuntu-root (ext4 or F2FS).
#   3. Falls back to USB CDC NCM (172.16.42.1/24) + Dropbear SSH rescue shell with
#      sfdisk, sgdisk, mke2fs, e2fsck 1.47+, mkfs.f2fs, fsck.f2fs, mkfs.fat, blkid, GNU tar
#      if no rootfs is found or j716f.rescue=1 is set.
# Output: out/initramfs-p1.cpio.gz (compact so boot.img < 40 MiB).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_WIN="${REPO_WIN:-$(cd "$SCRIPT_DIR/.." && pwd)}"
BUILD_ROOT="${BUILD_ROOT:-$HOME/work/j716f-build}"
WORK="$BUILD_ROOT/initramfs/p1-noble"
DEBS="$BUILD_ROOT/initramfs/debs-noble"
ROOTFS="$WORK/rootfs"
OUT_CPIO="$REPO_WIN/out/initramfs-p1.cpio.gz"

MIRROR="https://ports.ubuntu.com/ubuntu-ports"
DIST="noble"

# Auto-detect local WSL proxy (Clash etc.) for curl if not already exported
if [ -z "${https_proxy:-${HTTPS_PROXY:-}}" ]; then
  for port in 7897 7890 10809 10808; do
    if timeout 1 bash -c "</dev/tcp/127.0.0.1/$port" 2>/dev/null; then
      export http_proxy="http://127.0.0.1:$port"
      export https_proxy="http://127.0.0.1:$port"
      echo "Detected WSL proxy: $https_proxy"
      break
    fi
  done
fi

mkdir -p "$DEBS" "$REPO_WIN/out"
rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"

echo "=== [1/5] Checking Ubuntu $DIST arm64 package index ==="
if [ ! -f "$DEBS/Packages-main" ] || [ ! -f "$DEBS/Packages-universe" ]; then
  curl -fsSL "$MIRROR/dists/$DIST/main/binary-arm64/Packages.gz" | gunzip > "$DEBS/Packages-main"
  curl -fsSL "$MIRROR/dists/$DIST/universe/binary-arm64/Packages.gz" | gunzip > "$DEBS/Packages-universe"
fi

download_deb() {
  local pkg="$1"
  local rel=""
  rel="$(awk -v p="$pkg" '
    $0 == "Package: " p { found=1; next }
    found && /^Filename: / { print $2; exit }
    found && /^$/ { found=0 }
  ' "$DEBS/Packages-main" "$DEBS/Packages-universe")"
  if [ -z "$rel" ]; then
    echo "ERROR: package $pkg not found in $DIST arm64 index" >&2
    exit 1
  fi
  local base
  base="$(basename "$rel")"
  if [ ! -f "$DEBS/$base" ]; then
    echo "  Downloading $pkg ($base)..." >&2
    curl -fsSL "$MIRROR/$rel" -o "$DEBS/$base"
  else
    echo "  Cached $pkg ($base)" >&2
  fi
  echo "$DEBS/$base"
}

echo "=== [2/5] Downloading Ubuntu $DIST ARM64 packages (e2fsprogs 1.47 + f2fs-tools + gdisk) ==="
PKGS=(
  busybox-static
  dropbear-bin
  e2fsprogs
  f2fs-tools
  gdisk
  util-linux
  fdisk
  dosfstools
  tar
  libc6
  libcrypt1
  zlib1g
  libtommath1
  libtomcrypt1
  libgmp10
  libext2fs2t64
  libcom-err2
  libblkid1
  libuuid1
  libfdisk1
  libsmartcols1
  libmount1
  libtinfo6
  libreadline8t64
  libacl1
  libselinux1
  libpcre2-8-0
  liblz4-1
  liblzo2-2
  libstdc++6
  libgcc-s1
  libpopt0
)

DEB_FILES=()
for p in "${PKGS[@]}"; do
  DEB_FILES+=("$(download_deb "$p")")
done

echo "=== [3/5] Extracting ARM64 binaries and minimal shared libs ==="
STAGE="$WORK/stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"

for deb in "${DEB_FILES[@]}"; do
  dpkg-deb -x "$deb" "$STAGE"
done

mkdir -p "$ROOTFS"/{bin,sbin,usr/bin,usr/sbin,lib,lib/aarch64-linux-gnu,etc/dropbear,root/.ssh,proc,sys,dev,dev/pts,run,tmp,var/log,newroot,mnt}
chmod 1777 "$ROOTFS/tmp"

# Install busybox-static and applets
if [ -f "$STAGE/usr/bin/busybox" ]; then
  cp -a "$STAGE/usr/bin/busybox" "$ROOTFS/bin/busybox"
else
  cp -a "$STAGE/bin/busybox" "$ROOTFS/bin/busybox"
fi
chmod 0755 "$ROOTFS/bin/busybox"
for cmd in sh ash ls cat cp mv rm mkdir rmdir ln chmod chown mount umount \
           ip ifconfig route ping udhcpd dmesg ps top kill sleep grep egrep \
           sed awk head tail wc cut tr sort uniq find xargs hexdump dd df du \
           lsblk uname hostname id whoami env echo printf expr seq \
           gzip gunzip vi clear reset reboot poweroff halt sync mdev \
           udhcpc nc netstat ss tee touch mktemp stat readlink basename dirname \
           switch_root fdisk; do
  ln -sf busybox "$ROOTFS/bin/$cmd"
done
ln -sf ../bin/busybox "$ROOTFS/sbin/init"
ln -sf ../bin/busybox "$ROOTFS/sbin/switch_root"
ln -sf ../bin/busybox "$ROOTFS/sbin/reboot"
ln -sf ../bin/busybox "$ROOTFS/sbin/poweroff"
ln -sf ../bin/busybox "$ROOTFS/sbin/udhcpd"
ln -sf ../bin/busybox "$ROOTFS/sbin/ip"
ln -sf ../bin/busybox "$ROOTFS/sbin/ifconfig"

# Helper to copy binary from /bin, /sbin, /usr/bin, or /usr/sbin in stage
copy_bin() {
  local name="$1" dst="$2"
  for d in usr/sbin usr/bin sbin bin; do
    if [ -f "$STAGE/$d/$name" ] || [ -L "$STAGE/$d/$name" ]; then
      cp -aL "$STAGE/$d/$name" "$ROOTFS/$dst"
      chmod 0755 "$ROOTFS/$dst"
      return 0
    fi
  done
  echo "ERROR: binary $name not found in stage" >&2
  exit 1
}

# Dropbear SSH
copy_bin dropbear usr/sbin/dropbear
copy_bin dropbearkey usr/bin/dropbearkey

# Storage / switch_root / UFS GPT / F2FS / ext4 deploy tools
copy_bin blkid sbin/blkid
copy_bin e2fsck sbin/e2fsck
ln -sf e2fsck "$ROOTFS/sbin/fsck.ext4"
copy_bin mke2fs sbin/mke2fs
ln -sf mke2fs "$ROOTFS/sbin/mkfs.ext4"
copy_bin tune2fs sbin/tune2fs
copy_bin fsck.f2fs sbin/fsck.f2fs
copy_bin mkfs.f2fs sbin/mkfs.f2fs
copy_bin sfdisk sbin/sfdisk
copy_bin sgdisk sbin/sgdisk
copy_bin mkfs.fat sbin/mkfs.fat
ln -sf mkfs.fat "$ROOTFS/sbin/mkfs.vfat"
copy_bin tar bin/tar

# Dynamic loader (Noble usr-merged paths)
for ld in "$STAGE/usr/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1" \
          "$STAGE/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1" \
          "$STAGE/lib/ld-linux-aarch64.so.1"; do
  if [ -e "$ld" ]; then
    cp -aL "$ld" "$ROOTFS/lib/aarch64-linux-gnu/ld-linux-aarch64.so.1"
    ln -sf aarch64-linux-gnu/ld-linux-aarch64.so.1 "$ROOTFS/lib/ld-linux-aarch64.so.1"
    break
  fi
done

# Copy needed shared libraries
for pat in "libc.so*" "libcrypt.so*" "libz.so*" "libtommath.so*" "libtomcrypt.so*" \
           "libgmp.so*" "libutil.so*" "libnss_files.so*" "libm.so*" "ld-*.so*" \
           "libext2fs.so*" "libe2p.so*" "libcom_err.so*" "libblkid.so*" "libuuid.so*" \
           "libfdisk.so*" "libsmartcols.so*" "libmount.so*" "libtinfo.so*" "libreadline.so*" \
           "libacl.so*" "libselinux.so*" "libpcre2-8.so*" "libdl.so*" "libpthread.so*" "librt.so*" \
           "libf2fs.so*" "libf2fs_format.so*" "liblz4.so*" "liblzo2.so*" \
           "libstdc++.so*" "libgcc_s.so*" "libpopt.so*"; do
  for f in "$STAGE"/lib/aarch64-linux-gnu/$pat "$STAGE"/usr/lib/aarch64-linux-gnu/$pat; do
    if [ -e "$f" ] || [ -L "$f" ]; then
      cp -a "$f" "$ROOTFS/lib/aarch64-linux-gnu/"
    fi
  done
done

echo "=== [4/5] Verifying ARM64 binaries under qemu-aarch64-static ==="
qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/bin/busybox" --help 2>&1 | sed -n '1,1p'
qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/sbin/dropbear" -V
qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/sbin/blkid" -V
qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/sbin/e2fsck" -V 2>&1 | sed -n '1,1p'
qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/sbin/mke2fs" -V 2>&1 | sed -n '1,1p'
qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/sbin/fsck.f2fs" -V 2>&1 | sed -n '1,1p'
qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/sbin/mkfs.f2fs" -V 2>&1 | sed -n '1,1p'
qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/sbin/sfdisk" -v
qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/sbin/sgdisk" --version | sed -n '1,1p'
qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/sbin/mkfs.fat" --help 2>&1 | sed -n '1,1p' || true
qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/bin/tar" --version | sed -n '1,1p'

# Reuse persistent Dropbear host keys
HOSTKEY_DIR="$BUILD_ROOT/initramfs/hostkeys"
mkdir -p "$HOSTKEY_DIR"
if [ ! -f "$HOSTKEY_DIR/dropbear_ed25519_host_key" ]; then
  qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/dropbearkey" -t ed25519 -f "$HOSTKEY_DIR/dropbear_ed25519_host_key"
fi
if [ ! -f "$HOSTKEY_DIR/dropbear_rsa_host_key" ]; then
  qemu-aarch64-static -L "$ROOTFS" "$ROOTFS/usr/bin/dropbearkey" -t rsa -s 2048 -f "$HOSTKEY_DIR/dropbear_rsa_host_key"
fi
cp -a "$HOSTKEY_DIR"/dropbear_*_host_key "$ROOTFS/etc/dropbear/"
chmod 0600 "$ROOTFS/etc/dropbear"/dropbear_*_host_key

# System accounts & configs for rescue shell
cat > "$ROOTFS/etc/passwd" << 'EOF'
root:x:0:0:root:/root:/bin/sh
EOF
cat > "$ROOTFS/etc/group" << 'EOF'
root:x:0:
EOF
cat > "$ROOTFS/etc/shadow" << 'EOF'
root:*:0:0:99999:7:::
EOF
chmod 0600 "$ROOTFS/etc/shadow"
cat > "$ROOTFS/etc/shells" << 'EOF'
/bin/sh
/bin/ash
EOF
cat > "$ROOTFS/etc/nsswitch.conf" << 'EOF'
passwd: files
group: files
shadow: files
EOF
cat > "$ROOTFS/etc/hostname" << 'EOF'
j716f-rescue
EOF
cat > "$ROOTFS/etc/udhcpd.conf" << 'EOF'
start 172.16.42.2
end 172.16.42.10
interface usb0
max_leases 8
lease_file /tmp/udhcpd.leases
pidfile /run/udhcpd.pid
opt subnet 255.255.255.0
opt lease 3600
EOF

# Install user's SSH public keys (set SSH_PUBKEY_DIR to override)
AUTH_KEYS="$ROOTFS/root/.ssh/authorized_keys"
: > "$AUTH_KEYS"
for d in "${SSH_PUBKEY_DIR:-}" "${HOME:-/root}/.ssh" /mnt/c/Users/*/.ssh; do
  [ -n "$d" ] && [ -d "$d" ] || continue
  for pub in "$d"/*.pub; do
    if [ -f "$pub" ] && ! grep -Fqx "$(cat "$pub")" "$AUTH_KEYS" 2>/dev/null; then
      cat "$pub" >> "$AUTH_KEYS"
      echo "" >> "$AUTH_KEYS"
      echo "  Added SSH public key: $(basename "$pub")"
    fi
  done
done
chmod 0700 "$ROOTFS/root" "$ROOTFS/root/.ssh"
chmod 0600 "$AUTH_KEYS"

# Create /init: NEVER enable set -e in PID 1 so rescue fallback cannot panic the kernel!
cat > "$ROOTFS/init" << 'EOF'
#!/bin/sh
export PATH=/sbin:/bin:/usr/sbin:/usr/bin

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
mkdir -p /run /newroot
mount -t tmpfs tmpfs /run

log() {
  echo "[j716f-init] $*" > /dev/kmsg 2>/dev/null || true
  echo "[j716f-init] $*" > /dev/tty0 2>/dev/null || true
  echo "[j716f-init] $*"
}

ROOT_SPEC="auto"
FORCE_RESCUE=0
CMDLINE="$(cat /proc/cmdline 2>/dev/null || true)"
for arg in $CMDLINE; do
  case "$arg" in
    j716f.rescue=1|rescue) FORCE_RESCUE=1 ;;
    root=*) ROOT_SPEC="${arg#root=}" ;;
  esac
done

log "TB-J716F Noble Initramfs | kernel $(uname -r) | target=$ROOT_SPEC"

resolve_one() {
  case "$1" in
    PARTLABEL=*)
      /sbin/blkid -t "PARTLABEL=${1#PARTLABEL=}" -o device 2>/dev/null | head -n 1
      ;;
    LABEL=*)
      /sbin/blkid -t "LABEL=${1#LABEL=}" -o device 2>/dev/null | head -n 1
      ;;
    UUID=*)
      /sbin/blkid -t "UUID=${1#UUID=}" -o device 2>/dev/null | head -n 1
      ;;
    /dev/*)
      [ -b "$1" ] && echo "$1"
      ;;
  esac
}

resolve_root() {
  if [ "$ROOT_SPEC" != "auto" ]; then
    resolve_one "$ROOT_SPEC"
    return
  fi
  # Priority 1: Internal UFS 3.1 Linux partition (PARTLABEL=ubuntu_rootfs)
  dev="$(resolve_one "PARTLABEL=ubuntu_rootfs" || true)"
  if [ -n "$dev" ] && [ -b "$dev" ]; then
    echo "$dev"
    return
  fi
  # Priority 2: External microSD Ubuntu rootfs (LABEL=ubuntu-root)
  resolve_one "LABEL=ubuntu-root" || true
}

if [ "$FORCE_RESCUE" -eq 0 ]; then
  ROOT_DEV=""
  log "Waiting up to 8s for rootfs ($ROOT_SPEC)..."
  for i in $(seq 1 40); do
    ROOT_DEV="$(resolve_root || true)"
    if [ -n "$ROOT_DEV" ] && [ -b "$ROOT_DEV" ]; then
      break
    fi
    sleep 0.2
  done

  if [ -n "$ROOT_DEV" ] && [ -b "$ROOT_DEV" ]; then
    FSTYPE="$(/sbin/blkid -s TYPE -o value "$ROOT_DEV" 2>/dev/null || echo ext4)"
    log "Found rootfs device: $ROOT_DEV (fs=$FSTYPE)"

    FSCK_OK=0
    if [ "$FSTYPE" = "f2fs" ]; then
      /sbin/fsck.f2fs -p "$ROOT_DEV" > /dev/kmsg 2>&1
      FSCK_RC=$?
      log "fsck.f2fs exit code: $FSCK_RC"
      [ "$FSCK_RC" -le 1 ] && FSCK_OK=1
    else
      /sbin/e2fsck -p "$ROOT_DEV" > /dev/kmsg 2>&1
      FSCK_RC=$?
      log "e2fsck exit code: $FSCK_RC"
      [ "$FSCK_RC" -le 2 ] && FSCK_OK=1
    fi

    if [ "$FSCK_OK" -eq 1 ]; then
      MOUNT_OK=0
      if [ "$FSTYPE" = "f2fs" ]; then
        case "$ROOT_DEV" in
          /dev/mmcblk*)
            # BH201 SD 3.0 rejects CMD38 discard (-84); mount F2FS nodiscard on microSD
            mount -t f2fs -o rw,noatime,lazytime,nodiscard,atgc,compress_algorithm=lz4 "$ROOT_DEV" /newroot && MOUNT_OK=1
            ;;
          *)
            # Internal UFS 3.1 / USB3 SSD supports full async discard + LZ4 compression
            mount -t f2fs -o rw,noatime,lazytime,discard,atgc,compress_algorithm=lz4 "$ROOT_DEV" /newroot && MOUNT_OK=1
            ;;
        esac
      else
        mount -t ext4 -o rw,noatime "$ROOT_DEV" /newroot && MOUNT_OK=1
      fi

      if [ "$MOUNT_OK" -eq 1 ]; then
        INIT_BIN=""
        if [ -x /newroot/lib/systemd/systemd ] || [ -L /newroot/sbin/init ] || [ -x /newroot/sbin/init ]; then
          INIT_BIN="/sbin/init"
        elif [ -x /newroot/usr/lib/systemd/systemd ]; then
          INIT_BIN="/usr/lib/systemd/systemd"
        fi
        if [ -n "$INIT_BIN" ]; then
          log "Switching root to $ROOT_DEV ($FSTYPE, $INIT_BIN)..."
          mkdir -p /newroot/dev /newroot/proc /newroot/sys /newroot/run
          mount --move /dev /newroot/dev
          mount --move /proc /newroot/proc
          mount --move /sys /newroot/sys
          mount --move /run /newroot/run
          exec /sbin/switch_root /newroot "$INIT_BIN"
        else
          log "ERROR: $ROOT_DEV mounted, but no /sbin/init or systemd found! Unmounting -> rescue."
          umount /newroot || true
        fi
      else
        log "ERROR: failed to mount $ROOT_DEV ($FSTYPE) -> rescue."
      fi
    else
      log "ERROR: fsck reported serious errors (rc=$FSCK_RC) -> rescue."
    fi
  else
    log "Rootfs ($ROOT_SPEC) not found after 8s -> entering USB CDC NCM rescue shell."
  fi
else
  log "Rescue mode forced via cmdline -> entering USB CDC NCM rescue shell."
fi

# === Fallback: USB CDC NCM + Dropbear SSH Rescue Shell ===
mkdir -p /dev/pts /dev/shm /tmp /sys/fs/pstore
mount -t devpts devpts /dev/pts 2>/dev/null || true
mount -t tmpfs tmpfs /tmp 2>/dev/null || true
mount -t configfs configfs /sys/kernel/config 2>/dev/null || true
mount -t debugfs debugfs /sys/kernel/debug 2>/dev/null || true
mount -t pstore pstore /sys/fs/pstore 2>/dev/null || true

hostname j716f-rescue

if [ -c /dev/tty0 ]; then
  printf '\033[2J\033[H' > /dev/tty0 2>/dev/null || true
fi
log "============================================================"
log " Lenovo TB-J716F Rescue Shell (Noble e2fsck + F2FS + sgdisk)"
log " Kernel: $(uname -r) ($(uname -m))"
log " Tools : sgdisk, sfdisk, mkfs.f2fs, fsck.f2fs, mkfs.ext4, e2fsck, tar"
log "============================================================"

PSTORE_FILES="$(ls -A /sys/fs/pstore 2>/dev/null || true)"
if [ -n "$PSTORE_FILES" ]; then
  log "PSTORE FOUND: $PSTORE_FILES"
else
  log "PSTORE: empty"
fi

UDC=""
for i in $(seq 1 50); do
  UDC="$(ls /sys/class/udc 2>/dev/null | head -n 1 || true)"
  [ -n "$UDC" ] && break
  sleep 0.2
done

if [ -n "$UDC" ]; then
  log "Found USB UDC: $UDC -> configuring CDC NCM gadget..."
  G=/sys/kernel/config/usb_gadget/j716f
  mkdir -p "$G"
  echo 0x1d6b > "$G/idVendor"
  echo 0x0104 > "$G/idProduct"
  echo 0x0100 > "$G/bcdDevice"
  echo 0x0200 > "$G/bcdUSB"
  echo high-speed > "$G/max_speed" 2>/dev/null || true
  echo 0xEF > "$G/bDeviceClass"
  echo 0x02 > "$G/bDeviceSubClass"
  echo 0x01 > "$G/bDeviceProtocol"

  mkdir -p "$G/strings/0x409"
  echo "TBJ716F001" > "$G/strings/0x409/serialnumber"
  echo "Lenovo" > "$G/strings/0x409/manufacturer"
  echo "TB-J716F Mainline Rescue" > "$G/strings/0x409/product"

  mkdir -p "$G/configs/c.1/strings/0x409"
  echo "CDC NCM Network" > "$G/configs/c.1/strings/0x409/configuration"
  echo 250 > "$G/configs/c.1/MaxPower"

  echo 1 > "$G/os_desc/use"
  echo 0xcd > "$G/os_desc/b_vendor_code"
  echo "MSFT100" > "$G/os_desc/qw_sign"

  mkdir -p "$G/functions/ncm.usb0"
  echo "02:71:6f:00:00:02" > "$G/functions/ncm.usb0/host_addr"
  echo "02:71:6f:00:00:01" > "$G/functions/ncm.usb0/dev_addr"
  if [ -d "$G/functions/ncm.usb0/os_desc/interface.ncm" ]; then
    echo "WINNCM" > "$G/functions/ncm.usb0/os_desc/interface.ncm/compatible_id"
  fi

  ln -sf "$G/functions/ncm.usb0" "$G/configs/c.1/"
  ln -sf "$G/configs/c.1" "$G/os_desc/"

  echo "$UDC" > "$G/UDC"

  for i in $(seq 1 25); do
    [ -d /sys/class/net/usb0 ] && break
    sleep 0.2
  done

  if [ -d /sys/class/net/usb0 ]; then
    ip link set lo up
    ip addr add 172.16.42.1/24 dev usb0
    ip link set usb0 up
    touch /tmp/udhcpd.leases
    udhcpd /etc/udhcpd.conf
    log "USB NCM UP: usb0 = 172.16.42.1/24 (DHCP -> 172.16.42.2)"
  else
    log "ERROR: usb0 interface did not appear!"
  fi
else
  log "ERROR: No USB UDC appeared!"
fi

DROPBEAR_OPTS="-E -p 22"
if [ -s /root/.ssh/authorized_keys ]; then
  DROPBEAR_OPTS="$DROPBEAR_OPTS -s"
else
  DROPBEAR_OPTS="$DROPBEAR_OPTS -B"
fi
/usr/sbin/dropbear -r /etc/dropbear/dropbear_ed25519_host_key -r /etc/dropbear/dropbear_rsa_host_key $DROPBEAR_OPTS 2>/tmp/dropbear.log &
log "Rescue Dropbear SSH started on 172.16.42.1:22 (ssh root@172.16.42.1)"
log "Block devices: $(ls /dev/sd* /dev/mmc* 2>/dev/null | tr '\n' ' ')"

while true; do
  if [ -c /dev/tty0 ]; then
    /bin/sh < /dev/tty0 > /dev/tty0 2>&1 || sleep 2
  else
    /bin/sh || sleep 2
  fi
done
EOF
chmod 0755 "$ROOTFS/init"

echo "=== [5/5] Packing Noble initramfs CPIO (root:root) -> $OUT_CPIO ==="
(cd "$ROOTFS" && find . -print0 | cpio --null -ov --format=newc -R 0:0 2>/dev/null | gzip -9 > "$OUT_CPIO")
ls -lh "$OUT_CPIO"
