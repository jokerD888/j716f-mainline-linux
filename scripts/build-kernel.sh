#!/usr/bin/env bash
set -euo pipefail

# Build mainline ARM64 kernel + TB-J716F DTB inside WSL2 native ext4
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_WIN="${REPO_WIN:-$(cd "$SCRIPT_DIR/.." && pwd)}"
BUILD_ROOT="${BUILD_ROOT:-$HOME/work/j716f-build}"
KERNEL_SRC="$BUILD_ROOT/linux"
KERNEL_OUT="$BUILD_ROOT/out/kernel"
KERNEL_TAG="${KERNEL_TAG:-v6.18.71}"
KERNEL_GIT_URL="${KERNEL_GIT_URL:-https://git.kernel.org/pub/scm/linux/kernel/git/stable/linux.git}"

export ARCH=arm64
MAKE_ARGS=()
if [ "${USE_CLANG:-1}" = "1" ]; then
  if command -v clang-15 >/dev/null 2>&1 && command -v ld.lld-15 >/dev/null 2>&1; then
    export LLVM=-15
    export LLVM_IAS=1
    MAKE_ARGS+=(LLVM=-15 LLVM_IAS=1)
    echo "=== Toolchain: Clang/LLD 15 ($(clang-15 --version | head -n 1)) ==="
  elif command -v clang >/dev/null 2>&1 && command -v ld.lld >/dev/null 2>&1 && \
       [ "$(clang -dumpversion | cut -d. -f1)" -ge 15 ]; then
    export LLVM=1
    export LLVM_IAS=1
    MAKE_ARGS+=(LLVM=1 LLVM_IAS=1)
    echo "=== Toolchain: Clang/LLD ($(clang --version | head -n 1)) ==="
  else
    export CROSS_COMPILE=aarch64-linux-gnu-
    echo "=== Toolchain: GCC (${CROSS_COMPILE}gcc; Clang >=15 not found) ==="
  fi
else
  export CROSS_COMPILE=aarch64-linux-gnu-
  echo "=== Toolchain: GCC (${CROSS_COMPILE}gcc) ==="
fi

mkdir -p "$BUILD_ROOT" "$KERNEL_OUT" "$REPO_WIN/out"

if [ ! -d "$KERNEL_SRC/.git" ]; then
  echo "=== Shallow cloning Linux $KERNEL_TAG into $KERNEL_SRC (WSL2 ext4) ==="
  git clone --depth 1 --branch "$KERNEL_TAG" "$KERNEL_GIT_URL" "$KERNEL_SRC"
else
  echo "=== Using existing kernel tree at $KERNEL_SRC ==="
  git -C "$KERNEL_SRC" status -s
fi

# Apply optional patch series from repo (tracked via stamp so dependent patches stay incremental)
if [ -f "$REPO_WIN/patches/series" ]; then
  SERIES_HASH="$(
    (
      cat "$REPO_WIN/patches/series"
      while IFS= read -r p || [ -n "$p" ]; do
        p="${p%%#*}"; p="$(echo "$p" | xargs)"
        [ -z "$p" ] && continue
        sha256sum "$REPO_WIN/patches/$p"
      done < "$REPO_WIN/patches/series"
    ) | sha256sum | awk '{print $1}'
  )"
  STAMP_FILE="$KERNEL_SRC/.j716f-patches.sha256"
  if [ -f "$STAMP_FILE" ] && [ "$(cat "$STAMP_FILE")" = "$SERIES_HASH" ]; then
    echo "=== patches/series unchanged ($SERIES_HASH), keeping existing patched tree ==="
  else
    echo "=== Resetting kernel tree to pristine $KERNEL_TAG and applying patches/series ==="
    git -C "$KERNEL_SRC" reset --hard HEAD
    git -C "$KERNEL_SRC" clean -fd
    while IFS= read -r p || [ -n "$p" ]; do
      p="${p%%#*}"
      p="$(echo "$p" | xargs)"
      [ -z "$p" ] && continue
      patch_file="$REPO_WIN/patches/$p"
      echo "  [APPLY] $p"
      git -C "$KERNEL_SRC" apply "$patch_file"
    done < "$REPO_WIN/patches/series"
    echo "$SERIES_HASH" > "$STAMP_FILE"
  fi
fi

# Sync board DTS
DTS_SRC="$REPO_WIN/dts/sm8250-lenovo-j716f.dts"
DTS_DST="$KERNEL_SRC/arch/arm64/boot/dts/qcom/sm8250-lenovo-j716f.dts"
if [ ! -f "$DTS_SRC" ]; then
  echo "ERROR: $DTS_SRC does not exist yet. Complete live_fdt.dtb analysis and create board DTS first." >&2
  exit 1
fi
cp -f "$DTS_SRC" "$DTS_DST"
if ! grep -q "sm8250-lenovo-j716f.dtb" "$KERNEL_SRC/arch/arm64/boot/dts/qcom/Makefile"; then
  echo 'dtb-$(CONFIG_ARCH_QCOM) += sm8250-lenovo-j716f.dtb' >> "$KERNEL_SRC/arch/arm64/boot/dts/qcom/Makefile"
fi

echo "=== Configuring kernel (defconfig + j716f_bringup.fragment) ==="
make -C "$KERNEL_SRC" O="$KERNEL_OUT" "${MAKE_ARGS[@]}" defconfig
"$KERNEL_SRC/scripts/kconfig/merge_config.sh" -m -O "$KERNEL_OUT" \
  "$KERNEL_OUT/.config" \
  "$REPO_WIN/configs/j716f_bringup.fragment"
make -C "$KERNEL_SRC" O="$KERNEL_OUT" "${MAKE_ARGS[@]}" olddefconfig

echo "=== Building Image, qcom/sm8250-lenovo-j716f.dtb, and modules (-j$(nproc)) ==="
make -C "$KERNEL_SRC" O="$KERNEL_OUT" "${MAKE_ARGS[@]}" -j"$(nproc)" Image qcom/sm8250-lenovo-j716f.dtb modules

MOD_OUT="$BUILD_ROOT/out/modules"
rm -rf "$MOD_OUT"
mkdir -p "$MOD_OUT"
make -C "$KERNEL_SRC" O="$KERNEL_OUT" "${MAKE_ARGS[@]}" INSTALL_MOD_PATH="$MOD_OUT" INSTALL_MOD_STRIP=1 modules_install

cp -f "$KERNEL_OUT/arch/arm64/boot/Image" "$REPO_WIN/out/Image"
cp -f "$KERNEL_OUT/arch/arm64/boot/dts/qcom/sm8250-lenovo-j716f.dtb" "$REPO_WIN/out/sm8250-lenovo-j716f.dtb"

echo "=== Packaging stripped kernel modules -> $REPO_WIN/out/kernel-modules.tar.zst ==="
tar -C "$MOD_OUT" --owner=0 --group=0 --zstd -cf "$REPO_WIN/out/kernel-modules.tar.zst" lib/modules

echo "=== Build Complete ==="
ls -lh "$REPO_WIN/out/Image" "$REPO_WIN/out/sm8250-lenovo-j716f.dtb" "$REPO_WIN/out/kernel-modules.tar.zst"
