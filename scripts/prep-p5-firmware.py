#!/usr/bin/env python3
"""Prepare P5 firmware: Venus video codec squashed .mbn + per-speaker CS35L41 tuning symlinks."""
import importlib.util
import pathlib
import shutil
import sys

REPO = pathlib.Path(__file__).resolve().parents[1]
SRC = REPO / "firmware/extracted"
OUT = REPO / "out/p5-firmware"

spec = importlib.util.spec_from_file_location("prep_p4", REPO / "scripts/prep-p4-firmware.py")
prep_p4 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(prep_p4)


def main() -> int:
    if OUT.exists():
        shutil.rmtree(OUT)

    board_fw = OUT / "qcom/sm8250/lenovo/j716f"
    cirrus_fw = OUT / "cirrus"
    board_fw.mkdir(parents=True, exist_ok=True)
    cirrus_fw.mkdir(parents=True, exist_ok=True)

    raw_modem = SRC / "raw_modem"
    sz = prep_p4.squash_mdt_to_mbn(raw_modem / "venus.mdt", board_fw / "venus.mbn")
    print(f"  Squashed venus.mdt -> venus.mbn ({sz:,} bytes)")

    # Per-speaker CS35L41 tuning symlinks matching cirrus,subsystem-id = "j716f-1..4"
    for idx in (1, 2, 3, 4):
        (cirrus_fw / f"cs35l41-dsp1-spk-prot-j716f-{idx}.wmfw").symlink_to("cs35l41-dsp1-spk-prot.wmfw")
        (cirrus_fw / f"cs35l41-dsp1-spk-prot-j716f-{idx}.bin").symlink_to(f"cs35l41-dsp1-spk-prot{idx}.bin")

    print("=== Prepared P5 firmware tree ===")
    for p in sorted(OUT.rglob("*")):
        if p.is_symlink():
            print(f"  {'SYMLINK':>10s}  {p.relative_to(OUT)} -> {p.readlink()}")
        elif p.is_file():
            print(f"  {p.stat().st_size:>10d}  {p.relative_to(OUT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
