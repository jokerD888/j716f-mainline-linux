#!/usr/bin/env bash
set -euo pipefail

DRY_RUN=0
if [ "${1:-}" = "--dry-run" ]; then
  DRY_RUN=1
fi

echo "=== Installing ARM64 Linux kernel & Ubuntu rootfs build dependencies in WSL2 ==="

# Detect proxy even when invoked via non-login `wsl -- bash script.sh`
HTTP_P="${http_proxy:-${HTTP_PROXY:-}}"
HTTPS_P="${https_proxy:-${HTTPS_PROXY:-}}"

if [ -z "$HTTP_P" ]; then
  HTTP_P="$(bash -lc 'printf %s "${http_proxy:-${HTTP_PROXY:-}}"' 2>/dev/null || true)"
fi
if [ -z "$HTTPS_P" ]; then
  HTTPS_P="$(bash -lc 'printf %s "${https_proxy:-${HTTPS_PROXY:-}}"' 2>/dev/null || true)"
fi

# Fallback: probe common local Windows/WSL mirrored proxy ports if env is still empty
if [ -z "$HTTP_P" ]; then
  for port in 7897 7890 10809 10808; do
    if timeout 1 bash -c "</dev/tcp/127.0.0.1/$port" 2>/dev/null; then
      HTTP_P="http://127.0.0.1:$port"
      break
    fi
  done
fi
HTTPS_P="${HTTPS_P:-$HTTP_P}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
APT_MIRROR="${APT_MIRROR:-}"
APT_OPTS=(
  -o "Acquire::ForceIPv4=true"
  -o "Acquire::Retries=3"
  -o "Acquire::http::Timeout=15"
)

if [ -n "$APT_MIRROR" ]; then
  CODENAME="$(. /etc/os-release && echo "${VERSION_CODENAME:-noble}")"
  TMP_DIR="$(mktemp -d /tmp/j716f-apt.XXXXXX)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  mkdir -p "$TMP_DIR/sources.list.d"
  cat > "$TMP_DIR/sources.list" <<EOF
deb $APT_MIRROR $CODENAME main restricted universe multiverse
deb $APT_MIRROR $CODENAME-updates main restricted universe multiverse
deb $APT_MIRROR $CODENAME-backports main restricted universe multiverse
deb $APT_MIRROR $CODENAME-security main restricted universe multiverse
EOF
  APT_OPTS+=(
    -o "Dir::Etc::sourcelist=$TMP_DIR/sources.list"
    -o "Dir::Etc::sourceparts=$TMP_DIR/sources.list.d"
  )
fi

if [ -n "$HTTP_P" ]; then
  echo "Detected WSL proxy -> forwarding into apt-get: $HTTP_P"
  APT_OPTS+=(-o "Acquire::http::Proxy=$HTTP_P")
else
  echo "No local WSL proxy detected -> using direct IPv4."
fi
if [ -n "$HTTPS_P" ]; then
  APT_OPTS+=(-o "Acquire::https::Proxy=$HTTPS_P")
fi

if [ "$DRY_RUN" = "1" ]; then
  DRY_TMP="$(mktemp -d /tmp/j716f-apt-dry.XXXXXX)"
  trap 'rm -rf "$DRY_TMP"' EXIT
  mkdir -p "$DRY_TMP/lists/partial"
  apt-get "${APT_OPTS[@]}" -o "Dir::State::lists=$DRY_TMP/lists" -o "Dir::Cache=$DRY_TMP" update
  echo "=== DRY RUN OK ==="
  exit 0
fi

sudo apt-get "${APT_OPTS[@]}" update
sudo apt-get "${APT_OPTS[@]}" install -y \
  build-essential \
  bc bison flex libssl-dev libelf-dev libncurses-dev swig \
  dwarves cpio gzip lz4 xz-utils zstd \
  device-tree-compiler \
  gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu \
  clang lld llvm \
  python3 python3-pip \
  android-sdk-libsparse-utils mkbootimg \
  debootstrap qemu-user-static binfmt-support \
  dosfstools e2fsprogs f2fs-tools parted rsync curl wget git

echo ""
echo "=== Creating WSL2 native ext4 workspace ==="
mkdir -p "$HOME/work/j716f-build"/{linux,out,initramfs,rootfs,tools}

echo ""
echo "=== Verifying installation ==="
bash "$REPO_ROOT/scripts/check-wsl-env.sh"
