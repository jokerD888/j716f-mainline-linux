#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

echo "=== WSL2 System Info ==="
echo "Host: $(uname -a)"
echo "Home: $HOME"
echo "Cores: $(nproc)"
free -h
df -h "$HOME" "$REPO_ROOT"

echo ""
echo "=== Build Toolchain Check ==="
TOOLS=(
  gcc g++ make bison flex bc dtc python3 git cpio gzip lz4 xz zstd
  aarch64-linux-gnu-gcc aarch64-linux-gnu-ld clang lld llvm-objcopy
  mkbootimg unpack_bootimg simg2img debootstrap qemu-aarch64-static
  pkg-config swig libssl-dev
)
MISSING=()
for t in "${TOOLS[@]}"; do
  if [ "$t" = "libssl-dev" ]; then
    if dpkg -s libssl-dev >/dev/null 2>&1; then
      printf "  [OK]   %s\n" "$t"
    else
      printf "  [MISS] %s\n" "$t"
      MISSING+=("$t")
    fi
  elif command -v "$t" >/dev/null 2>&1; then
    printf "  [OK]   %-24s -> %s\n" "$t" "$(command -v "$t")"
  else
    printf "  [MISS] %s\n" "$t"
    MISSING+=("$t")
  fi
done

echo ""
echo "Missing count: ${#MISSING[@]}"
if [ "${#MISSING[@]}" -gt 0 ]; then
  echo "Missing list: ${MISSING[*]}"
fi
