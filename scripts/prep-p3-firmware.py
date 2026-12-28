#!/usr/bin/env python3
"""Prepare P3 firmware blobs (ath11k QCA6390 board-2.bin/board.bin/amss/m3, QCA BT, Goodix GT738x 444B cfg)."""
import pathlib
import shutil
import struct
import sys

REPO = pathlib.Path(__file__).resolve().parents[1]
SRC = REPO / "firmware/extracted"
OUT = REPO / "out/p3-firmware"

ATH11K_BOARD_MAGIC = b"QCA-ATH11K-BOARD\x00\x00\x00\x00"
ATH11K_BD_IE_BOARD = 0
ATH11K_BD_IE_BOARD_NAME = 0
ATH11K_BD_IE_BOARD_DATA = 1


def pad4(buf: bytes) -> bytes:
    rem = len(buf) % 4
    return buf if rem == 0 else buf + b"\x00" * (4 - rem)


def encode_ath11k_board2(entries: list[tuple[str, bytes]]) -> bytes:
    inner = bytearray()
    for name, data in entries:
        nb = name.encode("ascii")
        inner += struct.pack("<II", ATH11K_BD_IE_BOARD_NAME, len(nb)) + pad4(nb)
        inner += struct.pack("<II", ATH11K_BD_IE_BOARD_DATA, len(data)) + pad4(data)
    return (
        ATH11K_BOARD_MAGIC
        + struct.pack("<II", ATH11K_BD_IE_BOARD, len(inner))
        + pad4(bytes(inner))
    )


def slice_goodix_cfg(cfg_group: bytes) -> bytes:
    bin_len, head_csum = struct.unpack_from("<IB", cfg_group, 0)
    pkg_num = cfg_group[9]
    assert bin_len == len(cfg_group), f"bin_len={bin_len} != {len(cfg_group)}"
    assert (sum(cfg_group[5:]) & 0xFF) == head_csum, "container checksum mismatch"
    offsets = [struct.unpack_from("<H", cfg_group, 16 + 2 * i)[0] for i in range(pkg_num)]
    for i, off1 in enumerate(offsets):
        off2 = offsets[i + 1] if i + 1 < pkg_num else len(cfg_group)
        cfg_type = cfg_group[off1 + 19]
        payload = cfg_group[off1 + 121 : off2]
        if cfg_type == 1 and len(payload) == 444 and (sum(payload) & 0xFF) == 0:
            return payload
    raise RuntimeError("No valid 444-byte type-1 GT738x config found in goodix_cfg_group.bin")


def main() -> int:
    if OUT.exists():
        shutil.rmtree(OUT)

    ath_out = OUT / "ath11k/QCA6390/hw2.0"
    qca_out = OUT / "qca"
    gdx_out = OUT / "goodix"
    for d in (ath_out, qca_out, gdx_out):
        d.mkdir(parents=True, exist_ok=True)

    # 1. QCA6390 Wi-Fi 6 firmware + board-2.bin + board.bin fallback
    ath_src = SRC / "ath11k/QCA6390/hw2.0"
    shutil.copy2(ath_src / "amss.bin", ath_out / "amss.bin")
    shutil.copy2(ath_src / "m3.bin", ath_out / "m3.bin")
    bdf = (ath_src / "bdwlan.elf").read_bytes()
    (ath_out / "board.bin").write_bytes(bdf)

    entries = []
    for cid in (0, 1, 2):
        entries.append((f"bus=pci,qmi-chip-id={cid}", bdf))
        for bid in (0, 14, 255):
            entries.append((f"bus=pci,qmi-chip-id={cid},qmi-board-id={bid}", bdf))
            entries.append(
                (
                    f"bus=pci,vendor=17cb,device=1101,subsystem-vendor=17cb,subsystem-device=0108,qmi-chip-id={cid},qmi-board-id={bid}",
                    bdf,
                )
            )
    (ath_out / "board-2.bin").write_bytes(encode_ath11k_board2(entries))

    # 2. QCA6390 Bluetooth 5.2 firmware
    for fn in ("htbtfw20.tlv", "htnv20.bin"):
        shutil.copy2(SRC / "qca" / fn, qca_out / fn)

    # 3. Goodix GT738x (GT7385P/7386) 444-byte touch + MPP pen config
    cfg_444 = slice_goodix_cfg((SRC / "goodix/goodix_cfg_group.bin").read_bytes())
    (gdx_out / "j716f_cfg.bin").write_bytes(cfg_444)
    shutil.copy2(SRC / "goodix/goodix_cfg_group.bin", gdx_out / "goodix_cfg_group.bin")

    print("=== Prepared P3 firmware tree ===")
    for p in sorted(OUT.rglob("*")):
        if p.is_file():
            print(f"  {p.stat().st_size:>10d}  {p.relative_to(OUT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
