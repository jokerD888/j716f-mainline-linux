#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
OUT_DIR="${OUT_DIR:-$(cd "$DIR/../.." && pwd)/out}"
mkdir -p "$OUT_DIR"

WORK="/tmp/j716f-dtb-shim"
mkdir -p "$WORK"

CFLAGS="-ffreestanding -fno-builtin -fno-stack-protector -fno-asynchronous-unwind-tables -fno-pic -mstrict-align -mgeneral-regs-only -O2 -Wall -Wextra -Werror"

aarch64-linux-gnu-gcc $CFLAGS -c "$DIR/start.S" -o "$WORK/start.o"
aarch64-linux-gnu-gcc $CFLAGS -c "$DIR/shim.c"  -o "$WORK/shim.o"
aarch64-linux-gnu-ld -T "$DIR/linker.ld" -nostdlib -o "$WORK/shim.elf" "$WORK/start.o" "$WORK/shim.o"
if aarch64-linux-gnu-readelf -S "$WORK/shim.elf" | grep -q '\.got'; then
  echo "ERROR: .got section present in shim.elf!" >&2
  exit 1
fi
aarch64-linux-gnu-objcopy -O binary "$WORK/shim.elf" "$OUT_DIR/dtb-shim.bin"

SZ=$(stat -c%s "$OUT_DIR/dtb-shim.bin")
echo "Built $OUT_DIR/dtb-shim.bin ($SZ bytes)"
if [ "$SZ" -gt 8192 ]; then
  echo "ERROR: dtb-shim.bin exceeds 8192 bytes!" >&2
  exit 1
fi
