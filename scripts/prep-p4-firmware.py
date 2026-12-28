#!/usr/bin/env python3
"""Prepare P4 DSP remoteproc firmware (ADSP, CDSP, SLPI squashed .mbn + .jsn) & Cirrus CS35L41 DSP firmware."""
import pathlib
import shutil
import struct
import sys

REPO = pathlib.Path(__file__).resolve().parents[1]
SRC = REPO / "firmware/extracted"
OUT = REPO / "out/p4-firmware"


def squash_mdt_to_mbn(mdt_path: pathlib.Path, out_path: pathlib.Path) -> int:
    mdt = mdt_path.read_bytes()
    assert len(mdt) >= 52 and mdt[:4] == b"\x7fELF", f"Bad ELF header in {mdt_path}"
    ei_class, ei_data = mdt[4], mdt[5]
    endian = "<" if ei_data == 1 else ">"
    if ei_class == 1:
        e_phoff = struct.unpack_from(f"{endian}I", mdt, 28)[0]
        e_phentsize, e_phnum = struct.unpack_from(f"{endian}HH", mdt, 42)
    elif ei_class == 2:
        e_phoff = struct.unpack_from(f"{endian}Q", mdt, 32)[0]
        e_phentsize, e_phnum = struct.unpack_from(f"{endian}HH", mdt, 54)
    else:
        raise ValueError(f"Unsupported ELF class {ei_class}")

    parent = mdt_path.parent
    stem = mdt_path.stem
    phdrs = []
    max_end = 0
    for i in range(e_phnum):
        off = e_phoff + i * e_phentsize
        if ei_class == 1:
            p_type, p_offset, _, _, p_filesz, _, p_flags, _ = struct.unpack_from(f"{endian}8I", mdt, off)
        else:
            p_type, p_flags, p_offset, _, _, p_filesz, _, _ = struct.unpack_from(f"{endian}2I6Q", mdt, off)
        phdrs.append((i, p_type, p_flags, p_offset, p_filesz))
        if p_filesz > 0:
            max_end = max(max_end, p_offset + p_filesz)

    assert 0 < max_end <= 256 * 1024 * 1024, f"Bad image size {max_end}"
    img = bytearray(max_end)
    mdt_cursor = 0
    for i, p_type, p_flags, p_offset, p_filesz in phdrs:
        if p_filesz == 0:
            continue
        bfile = parent / f"{stem}.b{i:02d}"
        pool_type = (p_flags >> 24) & 0x7
        if bfile.exists():
            seg = bfile.read_bytes()
        elif i == 0:
            seg = mdt[:p_filesz]
        elif pool_type == 2 or p_type == 0:
            if mdt_cursor == 0:
                mdt_cursor = e_phoff + e_phentsize * e_phnum
            seg = mdt[mdt_cursor : mdt_cursor + p_filesz]
            mdt_cursor += p_filesz
        else:
            raise FileNotFoundError(f"Missing segment {bfile}")
        if len(seg) < p_filesz:
            seg = seg + b"\x00" * (p_filesz - len(seg))
        img[p_offset : p_offset + p_filesz] = seg[:p_filesz]

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(bytes(img))
    return len(img)


def main() -> int:
    if OUT.exists():
        shutil.rmtree(OUT)

    board_fw = OUT / "qcom/sm8250/lenovo/j716f"
    cirrus_fw = OUT / "cirrus"
    board_fw.mkdir(parents=True, exist_ok=True)
    cirrus_fw.mkdir(parents=True, exist_ok=True)

    raw_modem = SRC / "raw_modem"
    for stem in ("adsp", "cdsp", "slpi"):
        sz = squash_mdt_to_mbn(raw_modem / f"{stem}.mdt", board_fw / f"{stem}.mbn")
        print(f"  Squashed {stem}.mdt -> {stem}.mbn ({sz:,} bytes)")
    for jsn in sorted(raw_modem.glob("*.jsn")):
        shutil.copy2(jsn, board_fw / jsn.name)

    cirrus_src = SRC / "cirrus"
    for f in sorted(cirrus_src.glob("*")):
        if f.is_file():
            shutil.copy2(f, cirrus_fw / f.name)

    # Symlinks matching DT cirrus,subsystem-id = "j716f"
    (cirrus_fw / "cs35l41-dsp1-spk-prot-j716f.wmfw").symlink_to("cs35l41-dsp1-spk-prot.wmfw")
    (cirrus_fw / "cs35l41-dsp1-spk-prot-j716f.bin").symlink_to("cs35l41-dsp1-spk-prot1.bin")
    (cirrus_fw / "cs35l41-dsp1-spk-prot.bin").symlink_to("cs35l41-dsp1-spk-prot1.bin")

    print("=== Prepared P4 firmware tree ===")
    for p in sorted(OUT.rglob("*")):
        if p.is_symlink():
            print(f"  {'SYMLINK':>10s}  {p.relative_to(OUT)} -> {p.readlink()}")
        elif p.is_file():
            print(f"  {p.stat().st_size:>10d}  {p.relative_to(OUT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
