#!/usr/bin/env bash
set -euo pipefail

ZRAM_SIZE="${ZRAM_SIZE:-4608M}"
ZRAM_ALGO="${ZRAM_ALGO:-zstd}"

modprobe zram || true
if [ ! -e /dev/zram0 ]; then
  echo "ERROR: /dev/zram0 not available" >&2
  exit 1
fi

if swapon --show=NAME --noheadings | grep -qx '/dev/zram0'; then
  swapoff /dev/zram0
fi

echo 1 > /sys/block/zram0/reset
if grep -qw "$ZRAM_ALGO" /sys/block/zram0/comp_algorithm 2>/dev/null; then
  echo "$ZRAM_ALGO" > /sys/block/zram0/comp_algorithm
fi
echo "$ZRAM_SIZE" > /sys/block/zram0/disksize
mkswap -L zram0 /dev/zram0 >/dev/null
swapon -p 100 /dev/zram0
