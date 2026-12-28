#!/usr/bin/env bash
set -euo pipefail
mkdir -p /usr/share/alsa/ucm2/conf.d/sm8250
ln -sf ../../Qualcomm/sm8250/Lenovo-Xiaoxin-Pad-Pro-2021.conf "/usr/share/alsa/ucm2/conf.d/sm8250/Lenovo Xiaoxin Pad Pro 2021.conf"
ln -sf ../../Qualcomm/sm8250/Lenovo-Xiaoxin-Pad-Pro-2021.conf "/usr/share/alsa/ucm2/conf.d/sm8250/Lenovo-XiaoxinPadPro2021.conf"
sync
ls -la /usr/share/alsa/ucm2/conf.d/sm8250/
