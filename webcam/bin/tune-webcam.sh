#!/usr/bin/env bash
set -euo pipefail

DEV="${1:-/dev/video0}"
[[ -e "${DEV}" ]] || exit 0

v4l2-ctl -d "${DEV}" \
  --set-ctrl=power_line_frequency=1 \
  --set-ctrl=white_balance_automatic=1 \
  --set-ctrl=auto_exposure=3 \
  --set-ctrl=brightness=0 \
  --set-ctrl=hue=0 \
  --set-ctrl=contrast=16 \
  --set-ctrl=saturation=72 \
  --set-ctrl=gamma=100 \
  --set-ctrl=sharpness=2 \
  --set-ctrl=backlight_compensation=0 \
  --set-ctrl=focus_automatic_continuous=1
