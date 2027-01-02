#!/usr/bin/env bash
set -euo pipefail
ROOT="${1:-}"
[ "$ROOT" = "/" ] && ROOT=""
ROOT="${ROOT%/}"
DST="${ROOT}/usr/share/alsa/ucm2/conf.d/sm8250"
mkdir -p "$DST"
ln -sf ../../Qualcomm/sm8250/Lenovo-Xiaoxin-Pad-Pro-2021.conf "$DST/Lenovo Xiaoxin Pad Pro 2021.conf"
ln -sf ../../Qualcomm/sm8250/Lenovo-Xiaoxin-Pad-Pro-2021.conf "$DST/Lenovo-XiaoxinPadPro2021.conf"
ls -la "$DST/"
