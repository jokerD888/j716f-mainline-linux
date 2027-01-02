#!/usr/bin/env bash
set -euo pipefail

# Serialize concurrent boot & udev UDC rebind invocations
exec 9>/run/j716f-usb-gadget.lock
flock -w 8 9 || exit 0

G=/sys/kernel/config/usb_gadget/j716f

if ! mountpoint -q /sys/kernel/config; then
  mount -t configfs configfs /sys/kernel/config
fi

# Wait up to 3s for DWC3 UDC (avoids stalling ssh.service for 10s when booting in OTG host mode)
UDC=""
for _ in $(seq 1 15); do
  UDC="$(ls /sys/class/udc 2>/dev/null | head -n 1 || true)"
  [ -n "$UDC" ] && break
  sleep 0.2
done

if [ -z "$UDC" ]; then
  echo "j716f-usb-gadget: no UDC found in /sys/class/udc (host mode or not ready)" >&2
  exit 0
fi

# Fast path: if gadget is already bound to this UDC and usb0 has 172.16.42.1, leave it untouched
if [ -f "$G/UDC" ] && [ "$(cat "$G/UDC" 2>/dev/null || true)" = "$UDC" ]; then
  if ip addr show dev usb0 2>/dev/null | grep -q "172.16.42.1/24"; then
    ip link set usb0 up 2>/dev/null || true
    systemctl --no-block start j716f-usb-dhcp.service 2>/dev/null || true
    echo "j716f-usb-gadget: already UP usb0=172.16.42.1/24 on $UDC"
    exit 0
  fi
fi

# Tear down stale gadget cleanly if restarting after OTG host->device switch
if [ -d "$G" ]; then
  if [ -f "$G/UDC" ]; then
    echo "" > "$G/UDC" 2>/dev/null || true
  fi
  rm -f "$G/os_desc/c.1" "$G/configs/c.1/ncm.usb0" 2>/dev/null || true
  rmdir "$G/configs/c.1/strings/0x409" "$G/configs/c.1" "$G/functions/ncm.usb0" "$G/strings/0x409" "$G" 2>/dev/null || true
fi

mkdir -p "$G"
echo 0x1d6b > "$G/idVendor"
echo 0x0104 > "$G/idProduct"
echo 0x0100 > "$G/bcdDevice"
echo 0x0200 > "$G/bcdUSB"
# Cap the CDC NCM gadget to USB 2.0 High-Speed (426 Mbps) to avoid a Windows xHCI +
# DWC3 SuperSpeed ep0 Data-Phase stall on s2idle resume, while keeping USB Host (OTG)
# and DisplayPort Alt Mode at full USB 3.0 SuperSpeed.
echo high-speed > "$G/max_speed"
echo 0xEF > "$G/bDeviceClass"
echo 0x02 > "$G/bDeviceSubClass"
echo 0x01 > "$G/bDeviceProtocol"

mkdir -p "$G/strings/0x409"
echo "TBJ716F001" > "$G/strings/0x409/serialnumber"
echo "Lenovo" > "$G/strings/0x409/manufacturer"
echo "TB-J716F Ubuntu ARM64" > "$G/strings/0x409/product"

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

udevadm settle --timeout=5 2>/dev/null || true

for _ in $(seq 1 25); do
  [ -d /sys/class/net/usb0 ] && break
  sleep 0.2
done

if [ ! -d /sys/class/net/usb0 ]; then
  echo "j716f-usb-gadget: usb0 did not appear after binding $UDC" >&2
  exit 1
fi

ip addr flush dev usb0 2>/dev/null || true
ip addr add 172.16.42.1/24 dev usb0
ip link set usb0 up

# Allow DWC3 + USB2/USB3 PHYs to runtime-suspend usb30_prim_gdsc when cable is unplugged
for udev_p in a6f8800.usb a6f8800.usb/a600000.usb 88e3000.phy 88e8000.phy; do
  [ -w "/sys/devices/platform/soc@0/$udev_p/power/control" ] && \
    echo auto > "/sys/devices/platform/soc@0/$udev_p/power/control" 2>/dev/null || true
done

# Revive DHCP cleanly after OTG host->device re-entry even if previously failed/stopped
systemctl reset-failed j716f-usb-dhcp.service 2>/dev/null || true
systemctl --no-block start j716f-usb-dhcp.service 2>/dev/null || true

echo "j716f-usb-gadget: UP usb0=172.16.42.1/24 on $UDC"
