#!/usr/bin/env bash
set -euo pipefail

# Pack TB-J716F P1 Android Boot Image (v2-shim + mainline Image + P1 switch_root initramfs).
# Enforces size < 40 MiB (41,943,040 B) to stay safely under ZUI 15 AVB boot ceiling (42,291,200 B).

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_WIN="${REPO_WIN:-$(cd "$SCRIPT_DIR/.." && pwd)}"
KERNEL="$REPO_WIN/out/Image"
SHIM_BIN="$REPO_WIN/out/dtb-shim.bin"
SHIM_IMG="$REPO_WIN/out/shim-Image"
STOCK_BOOT="$REPO_WIN/device-dump/orig_boot_b.img"
STOCK_DTB="$REPO_WIN/out/stock_base_dtb.bin"
RAMDISK="${1:-$REPO_WIN/out/initramfs-p1.cpio.gz}"
DTB="$REPO_WIN/out/sm8250-lenovo-j716f.dtb"
OUT_IMG="${2:-$REPO_WIN/out/boot-p1.img}"

for f in "$KERNEL" "$RAMDISK" "$DTB" "$STOCK_BOOT"; do
  if [ ! -f "$f" ]; then
    echo "ERROR: missing input $f" >&2
    exit 1
  fi
done

CMDLINE="console=tty0 fbcon=font:TER16x32 msm.dpu_use_virtual_planes=1 fw_devlink.sync_state=timeout loglevel=7 panic=5"

echo "=== Packing P1 Android Boot Image (v2-shim) -> $OUT_IMG ==="
bash "$REPO_WIN/tools/dtb-shim/build-shim.sh"

python3 - "$STOCK_BOOT" "$STOCK_DTB" "$SHIM_BIN" "$DTB" "$KERNEL" "$SHIM_IMG" << 'PY'
import struct, sys
stock_boot, stock_dtb_out, shim_bin, ml_dtb, ml_img, shim_img_out = sys.argv[1:7]

with open(stock_boot, "rb") as f:
    hdr = f.read(4096)
    magic, ksz, kaddr, rsz, raddr, ssz, saddr, taddr, pgsz, hver, osver = struct.unpack("<8s10I", hdr[:48])
    assert magic == b"ANDROID!", f"Bad stock boot magic {magic!r}"
    assert hver == 2, f"Unexpected stock boot header_version {hver} (expected 2)"
    rec_sz = struct.unpack("<I", hdr[1632:1636])[0]
    dtb_sz = struct.unpack("<I", hdr[1648:1652])[0]
    align = lambda n: ((n + pgsz - 1) // pgsz) * pgsz
    dtb_off = pgsz + align(ksz) + align(rsz) + align(ssz) + align(rec_sz)
    f.seek(dtb_off)
    dtb_blob = f.read(dtb_sz)
dm, d0_sz = struct.unpack(">II", dtb_blob[:8])
assert dm == 0xd00dfeed, f"Bad stock DTB magic 0x{dm:x}"
with open(stock_dtb_out, "wb") as out:
    out.write(dtb_blob[:d0_sz])

DTB_OFF = 0x004000
KRN_OFF = 0x040000

sdata = bytearray(open(shim_bin, "rb").read())
ddata = open(ml_dtb, "rb").read()
kdata = open(ml_img, "rb").read()

assert len(sdata) <= 0x2000, f"shim too large: {len(sdata)}"
assert len(ddata) <= (KRN_OFF - DTB_OFF), f"mainline DTB too large: {len(ddata)}"
assert kdata[56:60] == b"ARMd", "mainline Image missing ARMd magic"

k_text_off, k_img_sz = struct.unpack("<QQ", kdata[8:24])
k_file_aligned = (len(kdata) + 7) & ~7
total_img_sz = ((KRN_OFF + 0x200000 + k_text_off + k_img_sz + 0xffff) & ~0xffff)

struct.pack_into("<Q", sdata, 0x10, total_img_sz)
struct.pack_into("<6Q", sdata, 0x40, DTB_OFF, len(ddata), KRN_OFF, k_file_aligned, k_text_off, k_img_sz)

with open(shim_img_out, "wb") as out:
    out.write(sdata)
    out.write(b"\x00" * (DTB_OFF - len(sdata)))
    out.write(ddata)
    out.write(b"\x00" * (KRN_OFF - DTB_OFF - len(ddata)))
    out.write(kdata)
    if k_file_aligned > len(kdata):
        out.write(b"\x00" * (k_file_aligned - len(kdata)))

print(f"  Assembled shim-Image: shim={len(sdata)} B, ml_dtb={len(ddata)} B, ml_Image={len(kdata)} B")
PY

mkbootimg \
  --header_version 2 \
  --pagesize 4096 \
  --base 0x00000000 \
  --kernel_offset 0x00008000 \
  --ramdisk_offset 0x01000000 \
  --second_offset 0x00000000 \
  --tags_offset 0x00000100 \
  --dtb_offset 0x01f00000 \
  --os_version 11.0.0 \
  --os_patch_level 2023-12-01 \
  --cmdline "$CMDLINE" \
  --kernel "$SHIM_IMG" \
  --ramdisk "$RAMDISK" \
  --dtb "$STOCK_DTB" \
  -o "$OUT_IMG"

SZ="$(stat -c %s "$OUT_IMG")"
MAX_SZ=41943040
echo "=== Boot image size: $SZ bytes ($(awk "BEGIN {printf \"%.2f\", $SZ/1048576}") MiB) / AVB limit 40.33 MiB ==="
if [ "$SZ" -ge "$MAX_SZ" ]; then
  echo "ERROR: $OUT_IMG ($SZ B) exceeds safe 40 MiB ceiling ($MAX_SZ B)!" >&2
  exit 1
fi

TEST_IMG="$REPO_WIN/out/boot-test.img"
if [ "$(realpath -m "$OUT_IMG")" != "$(realpath -m "$TEST_IMG")" ]; then
  cp -f "$OUT_IMG" "$TEST_IMG"
fi
ls -lh "$OUT_IMG" "$TEST_IMG"
