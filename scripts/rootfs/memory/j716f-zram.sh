#!/usr/bin/env bash
set -euo pipefail

ZRAM_SIZE="${ZRAM_SIZE:-4608M}"
ZRAM_ALGO="${ZRAM_ALGO:-auto}"

modprobe zram || true
if [ ! -e /dev/zram0 ]; then
  echo "ERROR: /dev/zram0 not available" >&2
  exit 1
fi

if swapon --show=NAME --noheadings | grep -qx '/dev/zram0'; then
  swapoff /dev/zram0
fi

echo 1 > /sys/block/zram0/reset

# Prefer LZ4 primary (3.2x-4.2x lower 4KB swap-in latency on SM8250) with optional
# ZSTD secondary recompression for cold/idle pages (CONFIG_ZRAM_MULTI_COMP).
# Gracefully falls back to zstd when running on a zstd-only kernel.
AVAIL="$(cat /sys/block/zram0/comp_algorithm 2>/dev/null || true)"
CHOSEN=""
if [ "$ZRAM_ALGO" = "auto" ]; then
  if printf '%s\n' "$AVAIL" | grep -qw "lz4"; then
    CHOSEN="lz4"
  elif printf '%s\n' "$AVAIL" | grep -qw "zstd"; then
    CHOSEN="zstd"
  fi
elif printf '%s\n' "$AVAIL" | grep -qw "$ZRAM_ALGO"; then
  CHOSEN="$ZRAM_ALGO"
fi

if [ -n "$CHOSEN" ]; then
  echo "$CHOSEN" > /sys/block/zram0/comp_algorithm
fi

if [ "$CHOSEN" = "lz4" ] && [ -w /sys/block/zram0/recomp_algorithm ]; then
  if printf '%s\n' "$AVAIL" | grep -qw "zstd"; then
    echo "algo=zstd priority=1" > /sys/block/zram0/recomp_algorithm 2>/dev/null || true
  fi
fi

echo "$ZRAM_SIZE" > /sys/block/zram0/disksize
mkswap -L zram0 /dev/zram0 >/dev/null
swapon -p 100 /dev/zram0
